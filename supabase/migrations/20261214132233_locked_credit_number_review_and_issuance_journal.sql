begin;
-- Separate production release switch. Number reservation is not legal issuance.
create function public.erp_live_credit_issue_enabled() returns boolean language sql stable security invoker set search_path=pg_catalog as $$select false$$;
revoke all on function public.erp_live_credit_issue_enabled() from public,anon,authenticated,service_role;
create table public.erp_einvoice_credit_reviews(
 draft_id uuid primary key references public.erp_einvoice_credit_drafts(id),
 reviewed_by uuid not null,
 reason_code text not null check(reason_code in ('DL8.61.1.A','DL8.61.1.C','DL8.61.1.D')),
 evidence_reference text not null check(length(btrim(evidence_reference)) between 8 and 250),
 reviewed_at timestamptz not null default clock_timestamp(),
 expires_at timestamptz not null,
 check(expires_at>reviewed_at and expires_at<=reviewed_at+interval '30 days')
);
create table public.erp_einvoice_credit_issuances(
 draft_id uuid primary key references public.erp_einvoice_credit_drafts(id),
 company_id integer not null references public.erp_company(id),
 original_submission_id uuid not null references public.erp_einvoice_live_submissions(id),
 number_year integer not null check(number_year between 2000 and 2100),
 number_seq integer not null check(number_seq between 1 and 999999999),
 credit_note_number text not null check(length(credit_note_number) between 1 and 64),
 issue_date date not null,
 reserved_by uuid not null,
 reserved_at timestamptz not null default clock_timestamp(),
 connection_attempt_id uuid not null,
 taxpayer_id text not null check(taxpayer_id ~ '^txpay_[A-Za-z0-9_-]+$'),
 grant_id text not null check(grant_id ~ '^tgr_[A-Za-z0-9_-]+$'),
 payload text,
 payload_sha256 text,
 validated_at timestamptz,
 approved_at timestamptz,
 idempotency_key text generated always as ('erp-credit-'||draft_id::text||'-'||payload_sha256) stored,
 status text not null default 'number_reserved' check(status in ('number_reserved','validated','submitting','uncertain','accepted')),
 document_id text unique check(document_id is null or document_id ~ '^inv_[A-Za-z0-9_-]{1,100}$'),
 accepted_at timestamptz,
 unique(company_id,number_year,number_seq),unique(company_id,credit_note_number),
 check((payload is null and payload_sha256 is null and validated_at is null and status='number_reserved') or
 (payload is not null and octet_length(payload)<=262144 and payload_sha256=encode(sha256(convert_to(payload,'UTF8')),'hex') and validated_at is not null and status<>'number_reserved')),
 check((approved_at is not null)=(status in ('submitting','uncertain','accepted'))),
 check((document_id is not null and accepted_at is not null)=(status='accepted'))
);
create table public.erp_einvoice_credit_observations(
 id uuid primary key default gen_random_uuid(),
 draft_id uuid not null references public.erp_einvoice_credit_issuances(draft_id),
 document_id text not null,
 delivery_status text not null check(delivery_status in ('queued','processing','delivered','delivered_confirmed','failed','rejected','attention_required')),
 reporting_status text not null check(reporting_status in ('pending','reported','not_compliant','withdrawn')),
 response_sha256 text not null check(response_sha256 ~ '^[0-9a-f]{64}$'),
 observed_at timestamptz not null default clock_timestamp()
);
create index credit_observation_latest on public.erp_einvoice_credit_observations(draft_id,observed_at desc,id desc);
alter table public.erp_einvoice_credit_reviews enable row level security;
alter table public.erp_einvoice_credit_issuances enable row level security;
alter table public.erp_einvoice_credit_observations enable row level security;
revoke all on public.erp_einvoice_credit_reviews,public.erp_einvoice_credit_issuances,public.erp_einvoice_credit_observations from public,anon,authenticated,service_role;
create trigger credit_review_immutable before update or delete on public.erp_einvoice_credit_reviews for each row execute function public.erp_live_evidence_immutable();
create trigger credit_observation_immutable before update or delete on public.erp_einvoice_credit_observations for each row execute function public.erp_live_evidence_immutable();
create function public.erp_credit_issuance_guard() returns trigger language plpgsql security invoker set search_path=pg_catalog as $$
begin
 if tg_op='DELETE' then raise exception 'Credit issuance history cannot be deleted' using errcode='22023'; end if;
 if (new.draft_id,new.company_id,new.original_submission_id,new.number_year,new.number_seq,new.credit_note_number,new.issue_date,new.reserved_by,new.reserved_at,new.connection_attempt_id,new.taxpayer_id,new.grant_id) is distinct from (old.draft_id,old.company_id,old.original_submission_id,old.number_year,old.number_seq,old.credit_note_number,old.issue_date,old.reserved_by,old.reserved_at,old.connection_attempt_id,old.taxpayer_id,old.grant_id) then raise exception 'Credit identity immutable' using errcode='22023'; end if;
 if old.payload is not null and (new.payload,new.payload_sha256,new.validated_at) is distinct from (old.payload,old.payload_sha256,old.validated_at) then raise exception 'Validated credit immutable' using errcode='22023'; end if;
 if old.approved_at is not null and new.approved_at is distinct from old.approved_at then raise exception 'Approval immutable' using errcode='22023'; end if;
 if not ((old.status='number_reserved' and new.status='validated') or (old.status='validated' and new.status='submitting') or (old.status='submitting' and new.status in ('uncertain','accepted')) or (old.status='uncertain' and new.status='accepted')) then raise exception 'Invalid credit transition' using errcode='22023'; end if;
 return new;
end $$;
revoke all on function public.erp_credit_issuance_guard() from public,anon,authenticated,service_role;
create trigger credit_issuance_guard before update or delete on public.erp_einvoice_credit_issuances for each row execute function public.erp_credit_issuance_guard();
-- A numbered plan cannot be abandoned; number and audit trail must be retained.
create function public.erp_credit_no_numbered_abandonment() returns trigger language plpgsql security invoker set search_path=pg_catalog as $$
begin
 if exists(select 1 from public.erp_einvoice_credit_issuances where draft_id=new.draft_id) then raise exception 'Numbered credit requires controlled disposition' using errcode='22023'; end if;
 return new;
end $$;
revoke all on function public.erp_credit_no_numbered_abandonment() from public,anon,authenticated,service_role;
create trigger credit_no_numbered_abandonment before insert on public.erp_einvoice_credit_abandonments for each row execute function public.erp_credit_no_numbered_abandonment();

create function public.erp_credit_review_current(p_company integer,p_user uuid,p_draft uuid) returns boolean language sql security invoker set search_path=pg_catalog as $$
 select public.erp_live_credit_issue_enabled() and public.erp_live_submission_release_enabled() and exists(
 select 1 from public.erp_einvoice_credit_drafts d
 join public.erp_einvoice_credit_reviews v on v.draft_id=d.id
 join public.erp_company_access a on a.company_id=d.company_id and a.user_id=p_user
 join public.erp_members m on m.user_id=a.user_id and m.active and m.role='admin'
 join public.erp_company_access b on b.company_id=d.company_id and b.user_id=v.reviewed_by
 join public.erp_members n on n.user_id=b.user_id and n.active and n.role='admin'
 join public.erp_einvoice_live_submissions s on s.id=d.original_submission_id and s.company_id=d.company_id and s.status='accepted' and s.document_id=d.original_document_id
 join public.erp_wafeq_live_connections l on l.company_id=d.company_id and l.attempt_id=s.connection_attempt_id and l.taxpayer_id=s.taxpayer_id and l.grant_id=s.grant_id and l.status='authorized' and l.requested_mode='outgoing' and l.approved_scopes=array['invoices:read','invoices:write','taxpayer:read']
 join lateral (select o.delivery_status,o.reporting_status from public.erp_einvoice_live_observations o where o.submission_id=s.id and o.document_id=s.document_id order by o.observed_at desc,o.id desc limit 1) last on true
 where d.id=p_draft and d.company_id=p_company and d.prepared_by=p_user and v.reviewed_by<>p_user and v.reviewed_at<=clock_timestamp() and v.expires_at>clock_timestamp()
 and last.delivery_status='delivered_confirmed' and last.reporting_status='reported'
 and not exists(select 1 from public.erp_einvoice_credit_abandonments z where z.draft_id=d.id)
 and d.vat_fils=round(d.net_fils::numeric*0.05)
 )
$$;
revoke all on function public.erp_credit_review_current(integer,uuid,uuid) from public,anon,authenticated,service_role;
create function public.erp_credit_reserve_number(p_company integer,p_user uuid,p_draft uuid) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare d public.erp_einvoice_credit_drafts%rowtype; s public.erp_einvoice_live_submissions%rowtype; q public.erp_einvoice_credit_issuances%rowtype; y integer; n integer; day date; num text;
begin
 if not public.erp_live_credit_issue_enabled() then raise exception 'Credit issuance locked' using errcode='42501'; end if;
 select * into d from public.erp_einvoice_credit_drafts where id=p_draft and company_id=p_company;
 if not found then raise exception 'Credit draft unavailable' using errcode='22023'; end if;
 select * into strict s from public.erp_einvoice_live_submissions where id=d.original_submission_id and company_id=p_company for update;
 if not public.erp_credit_review_current(p_company,p_user,p_draft) then raise exception 'Independent credit review required' using errcode='42501'; end if;
 select * into q from public.erp_einvoice_credit_issuances where draft_id=d.id;
 if found then return to_jsonb(q); end if;
 -- Earlier active plans must be reconciled before issuing the next credit.
 if exists(select 1 from public.erp_einvoice_credit_drafts c where c.original_submission_id=s.id and (c.prepared_at,c.id)<(d.prepared_at,d.id) and not exists(select 1 from public.erp_einvoice_credit_abandonments z where z.draft_id=c.id) and not exists(select 1 from public.erp_einvoice_credit_issuances x join lateral(select o.delivery_status,o.reporting_status from public.erp_einvoice_credit_observations o where o.draft_id=x.draft_id and o.document_id=x.document_id order by o.observed_at desc,o.id desc limit 1) last on true where x.draft_id=c.id and x.status='accepted' and last.delivery_status='delivered_confirmed' and last.reporting_status='reported')) then raise exception 'Earlier credit not reconciled' using errcode='22023'; end if;
 day:=(clock_timestamp() at time zone 'Asia/Dubai')::date;y:=extract(year from day)::integer;
 perform pg_advisory_xact_lock(p_company,y);
 select coalesce(max(number_seq),0)+1 into n from public.erp_einvoice_credit_issuances where company_id=p_company and number_year=y;
 num:='ECN-'||y||'-'||lpad(n::text,6,'0');
 if n>999999 then raise exception 'Credit numbering capacity exceeded' using errcode='22023'; end if;
 if exists(select 1 from public.erp_invoices where company_id=p_company and invoice_number=num) or exists(select 1 from public.erp_invoice_credits where company_id=p_company and credit_number=num) then raise exception 'Credit numbering conflict' using errcode='22023'; end if;
 insert into public.erp_einvoice_credit_issuances(draft_id,company_id,original_submission_id,number_year,number_seq,credit_note_number,issue_date,reserved_by,connection_attempt_id,taxpayer_id,grant_id) values(d.id,p_company,s.id,y,n,num,day,p_user,s.connection_attempt_id,s.taxpayer_id,s.grant_id) returning * into q;
 return to_jsonb(q);
end $$;
revoke all on function public.erp_credit_reserve_number(integer,uuid,uuid) from public,anon,authenticated,service_role;
create function public.erp_credit_store_validation(p_company integer,p_user uuid,p_draft uuid,p_payload text,p_response jsonb) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare q public.erp_einvoice_credit_issuances%rowtype; d public.erp_einvoice_credit_drafts%rowtype; s public.erp_einvoice_live_submissions%rowtype; v public.erp_einvoice_credit_reviews%rowtype; expected jsonb; h text;
begin
 if not public.erp_credit_review_current(p_company,p_user,p_draft) then raise exception 'Credit review required' using errcode='42501'; end if;
 select * into strict d from public.erp_einvoice_credit_drafts where id=p_draft and company_id=p_company;
 select * into strict s from public.erp_einvoice_live_submissions where id=d.original_submission_id and company_id=p_company for update;
 select * into strict q from public.erp_einvoice_credit_issuances where draft_id=d.id and company_id=p_company for update;
 select * into strict v from public.erp_einvoice_credit_reviews where draft_id=d.id;
 if q.reserved_by<>p_user or q.issue_date<>(clock_timestamp() at time zone 'Asia/Dubai')::date or not public.erp_credit_review_current(p_company,p_user,p_draft) then raise exception 'Number or review no longer current' using errcode='42501'; end if;
 expected:=jsonb_build_object('credit_note_number',q.credit_note_number,'issue_date',q.issue_date::text,'source_id',d.id::text,'currency','AED','previous_invoice_source','ap','previous_document_id',s.document_id,'credit_note_reason_code',v.reason_code,'customer',s.payload::jsonb->'customer','line_items',jsonb_build_array(jsonb_build_object('description',d.reason,'quantity',1,'unit_code','E48','unit_price',d.net_fils::numeric/100,'tax_category','S','tax_percent',5)));
 if p_payload is null or octet_length(p_payload)>262144 or p_payload::jsonb is distinct from expected or p_response->'valid' is distinct from 'true'::jsonb or p_response->>'invoice_id' is distinct from q.credit_note_number or p_response->>'invoice_type_code' is distinct from '381' or p_response->>'profile_execution_id' is distinct from '00000000' or p_response->>'effective_recipient_id' is distinct from expected#>>'{customer,id}' or p_response->>'route' is distinct from 'delivery' or p_response->'errors' is distinct from '[]'::jsonb or p_response->'warnings' is distinct from '[]'::jsonb then raise exception 'Credit validation mismatch' using errcode='22023'; end if;
 h:=encode(sha256(convert_to(p_payload,'UTF8')),'hex');
 if q.status='validated' and q.payload_sha256=h and q.payload=p_payload then return to_jsonb(q); end if;
 if q.status<>'number_reserved' then raise exception 'Credit already validated or submitted' using errcode='22023'; end if;
 update public.erp_einvoice_credit_issuances set payload=p_payload,payload_sha256=h,validated_at=clock_timestamp(),status='validated' where draft_id=d.id returning * into q;
 return to_jsonb(q);
end $$;
revoke all on function public.erp_credit_store_validation(integer,uuid,uuid,text,jsonb) from public,anon,authenticated,service_role;
create function public.erp_credit_claim(p_company integer,p_user uuid,p_draft uuid,p_hash text) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare q public.erp_einvoice_credit_issuances%rowtype; d public.erp_einvoice_credit_drafts%rowtype;
begin
 if not public.erp_credit_review_current(p_company,p_user,p_draft) then raise exception 'Credit review required' using errcode='42501'; end if;
 select * into strict d from public.erp_einvoice_credit_drafts where id=p_draft and company_id=p_company;
 perform 1 from public.erp_einvoice_live_submissions where id=d.original_submission_id and company_id=p_company for update;
 select * into q from public.erp_einvoice_credit_issuances where draft_id=p_draft and company_id=p_company for update;
 if not found or q.status<>'validated' or q.reserved_by<>p_user or q.payload_sha256 is distinct from p_hash or q.validated_at<clock_timestamp()-interval '10 minutes' or q.issue_date<>(clock_timestamp() at time zone 'Asia/Dubai')::date or not public.erp_credit_review_current(p_company,p_user,p_draft) then return null; end if;
 update public.erp_einvoice_credit_issuances set approved_at=clock_timestamp(),status='submitting' where draft_id=p_draft returning * into q;
 return to_jsonb(q);
end $$;
revoke all on function public.erp_credit_claim(integer,uuid,uuid,text) from public,anon,authenticated,service_role;
create function public.erp_credit_mark_uncertain(p_company integer,p_draft uuid) returns boolean language plpgsql security invoker set search_path=pg_catalog as $$
begin
 if not public.erp_live_credit_issue_enabled() then raise exception 'Credit issuance locked' using errcode='42501'; end if;
 update public.erp_einvoice_credit_issuances set status='uncertain' where company_id=p_company and draft_id=p_draft and status='submitting';return found;
end $$;
revoke all on function public.erp_credit_mark_uncertain(integer,uuid) from public,anon,authenticated,service_role;
-- Receipt + document lookup only; independently bind source, type, party,
-- original reference and total. Provider response fields remain fail-closed.
create function public.erp_credit_record_observation(p_company integer,p_draft uuid,p_receipt_http integer,p_receipt jsonb,p_doc jsonb) returns jsonb language plpgsql security invoker set search_path=pg_catalog as $$
declare q public.erp_einvoice_credit_issuances%rowtype; d public.erp_einvoice_credit_drafts%rowtype; doc text; ds text; rs text; amount text; x jsonb;
begin
 if not public.erp_live_credit_issue_enabled() or not public.erp_live_submission_release_enabled() then raise exception 'Credit issuance locked' using errcode='42501'; end if;
 select * into d from public.erp_einvoice_credit_drafts where id=p_draft and company_id=p_company;
 if not found then return null; end if;
 perform 1 from public.erp_einvoice_live_submissions where id=d.original_submission_id and company_id=p_company for update;
 select * into q from public.erp_einvoice_credit_issuances where draft_id=p_draft and company_id=p_company for update;
 if not found or q.status not in ('submitting','uncertain','accepted') or not exists(select 1 from public.erp_wafeq_live_connections l where l.company_id=p_company and l.attempt_id=q.connection_attempt_id and l.grant_id=q.grant_id and l.taxpayer_id=q.taxpayer_id and l.status='authorized' and l.requested_mode='outgoing') then return null; end if;
 if q.status='accepted' then doc:=q.document_id;
 else
 doc:=p_receipt->>'document_id';
 if p_receipt->'success'='false'::jsonb or coalesce(doc,'') !~ '^inv_[A-Za-z0-9_-]{1,100}$' or doc=d.original_document_id or not coalesce((p_receipt_http=202 and p_receipt->>'status'='queued') or (p_receipt_http=200 and p_receipt->>'status' in ('delivered','failed')),false) then return null; end if;
 end if;
 if p_doc is null or octet_length(p_doc::text)>262144 then return null; end if;
 x:=case when jsonb_typeof(p_doc->'document')='object' then p_doc->'document' when jsonb_typeof(p_doc->'invoice')='object' then p_doc->'invoice' when jsonb_typeof(p_doc->'data')='object' then p_doc->'data' else p_doc end;
 amount:=x->>'total';ds:=x->>'delivery_status';rs:=x->>'tdd_status';
 if coalesce(amount,'') !~ '^[0-9]{1,10}(\.[0-9]{1,2})?$' or amount::numeric*100<>d.total_fils or x->>'document_id' is distinct from doc or x->>'source_id' is distinct from d.id::text or x->>'invoice_number' is distinct from q.credit_note_number or x->>'invoice_type_code' is distinct from '381' or x->>'previous_document_id' is distinct from d.original_document_id or x->>'currency' is distinct from 'AED' or x->>'recipient_id' is distinct from q.payload::jsonb#>>'{customer,id}' or not coalesce(ds in ('queued','processing','delivered','delivered_confirmed','failed','rejected','attention_required'),false) or not coalesce(rs in ('pending','reported','not_compliant','withdrawn'),false) then return null; end if;
 if exists(select 1 from public.erp_einvoice_live_submissions s where s.document_id=doc) then return null; end if;
 if q.status<>'accepted' then update public.erp_einvoice_credit_issuances set status='accepted',document_id=doc,accepted_at=clock_timestamp() where draft_id=d.id; end if;
 insert into public.erp_einvoice_credit_observations(draft_id,document_id,delivery_status,reporting_status,response_sha256) values(d.id,doc,ds,rs,encode(sha256(convert_to(p_doc::text,'UTF8')),'hex'));
 return jsonb_build_object('status','observed','delivery_status',ds,'reporting_status',rs);
end $$;
revoke all on function public.erp_credit_record_observation(integer,uuid,integer,jsonb,jsonb) from public,anon,authenticated,service_role;
commit;