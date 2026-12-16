-- M26 commercial registration candidate. Apply only to disposable CI
-- or separately approved commercial project. Never apply to internal ERP.
begin;
create table erp_private.registration_gate(
 singleton boolean primary key default true check(singleton),
 enabled boolean not null default false
);
insert into erp_private.registration_gate values(true,false);
alter table erp_private.registration_gate enable row level security;
revoke all on erp_private.registration_gate from public,anon,authenticated,service_role;

create table erp_private.registration_requests(
 applicant uuid primary key references auth.users(id) on delete restrict,
 request_id uuid not null unique default gen_random_uuid(),
 legal_name text not null check(length(legal_name) between 1 and 250),
 short_name text not null check(length(short_name) between 1 and 100),
 owner_name text not null check(length(owner_name) between 1 and 150),
 state text not null default 'pending' check(state in ('pending','approved','rejected')),
 submitted_at timestamptz not null default now(),
 reviewed_by uuid references erp_private.saas_operators(user_id),
 reviewed_at timestamptz,
 review_reference text,
 company_id integer unique references public.erp_company(id),
 check((state='pending' and reviewed_by is null and reviewed_at is null and review_reference is null and company_id is null)
 or (state in ('approved','rejected') and reviewed_by is not null and reviewed_at is not null
 and length(review_reference) between 1 and 150 and (company_id is not null)=(state='approved')))
);
alter table erp_private.registration_requests enable row level security;
revoke all on erp_private.registration_requests from public,anon,authenticated,service_role;

create function erp_private.registration_status()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare u uuid:=auth.uid(); result jsonb;
begin
 if u is null or not erp_private.saas_identity_session() then return null;end if;
 if not exists(select 1 from auth.users a where a.id=u and a.email_confirmed_at is not null) then return null;end if;
 select jsonb_build_object('state',r.state) into result from erp_private.registration_requests r where applicant=u;
 if found then return result;end if;
 if not exists(select 1 from erp_private.registration_gate where enabled)
 or exists(select 1 from public.erp_members where user_id=u)
 or exists(select 1 from public.erp_company_access where user_id=u)
 or exists(select 1 from erp_private.project_viewer_members where user_id=u)
 or exists(select 1 from erp_private.saas_operators where user_id=u) then return null;end if;
 return jsonb_build_object('state','not_requested');
end $$;
create function erp_private.request_registration(p_legal text,p_short text,p_name text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare u uuid:=auth.uid(); prior erp_private.registration_requests%rowtype;
begin
 if u is null or not erp_private.saas_identity_session() then raise exception 'Verified session required' using errcode='42501';end if;
 perform 1 from erp_private.registration_gate where enabled for share;
 if not found then raise exception 'Registration unavailable' using errcode='42501';end if;
 perform 1 from auth.users where id=u and email_confirmed_at is not null and deleted_at is null and not coalesce(is_anonymous,false) and (banned_until is null or banned_until<=statement_timestamp()) for update;
 if not found then raise exception 'Verified email required' using errcode='42501';end if;
 if exists(select 1 from public.erp_members where user_id=u)
 or exists(select 1 from public.erp_company_access where user_id=u)
 or exists(select 1 from erp_private.project_viewer_members where user_id=u)
 or exists(select 1 from erp_private.saas_operators where user_id=u) then raise exception 'Registration unavailable' using errcode='42501';end if;
 p_legal:=btrim(coalesce(p_legal,''));p_short:=btrim(coalesce(p_short,''));p_name:=btrim(coalesce(p_name,''));
 if length(p_legal) not between 1 and 250 or length(p_short) not between 1 and 100 or length(p_name) not between 1 and 150 then raise exception 'Invalid company details' using errcode='22023';end if;
 select * into prior from erp_private.registration_requests where applicant=u;
 if found then
  if (prior.legal_name,prior.short_name,prior.owner_name) is distinct from (p_legal,p_short,p_name) then raise exception 'Request already submitted' using errcode='23505';end if;
  return jsonb_build_object('state',prior.state);
 end if;
 insert into erp_private.registration_requests(applicant,legal_name,short_name,owner_name) values(u,p_legal,p_short,p_name);
 return jsonb_build_object('state','pending');
end $$;
create function erp_private.registration_queue()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
begin
 if not erp_private.current_saas_operator() then raise exception 'Operator required' using errcode='42501';end if;
 return (select coalesce(jsonb_agg(to_jsonb(q) order by q.submitted_at,q.request_id),'[]'::jsonb)
 from (select r.request_id,r.legal_name,r.short_name,r.owner_name,a.email,r.submitted_at
 from erp_private.registration_requests r join auth.users a on a.id=r.applicant
 where r.state='pending' order by r.submitted_at,r.request_id limit 100) q);
end $$;
create function erp_private.review_registration(p_request uuid,p_decision text,p_reference text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare actor uuid:=auth.uid(); r erp_private.registration_requests%rowtype; c integer;
begin
 if not erp_private.current_saas_operator() then raise exception 'Operator required' using errcode='42501';end if;
 perform 1 from erp_private.saas_operators where user_id=actor and active for update;
 if not found or not erp_private.current_saas_operator() then raise exception 'Operator required' using errcode='42501';end if;
 perform 1 from erp_private.registration_gate where enabled for share;
 if not found then raise exception 'Registration unavailable' using errcode='42501';end if;
 p_reference:=btrim(coalesce(p_reference,''));
 if p_request is null or p_decision is null or p_decision not in ('approved','rejected') or length(p_reference) not between 1 and 150 then raise exception 'Invalid review' using errcode='22023';end if;
 -- Lock company allocation before applicant/request to match provision lock order.
 lock table public.erp_company in share row exclusive mode;
 select * into r from erp_private.registration_requests where request_id=p_request for update;
 if not found then raise exception 'Unknown request' using errcode='22023';end if;
 if r.state<>'pending' then
  if (r.state,r.reviewed_by,r.review_reference) is distinct from (p_decision,actor,p_reference) then raise exception 'Conflicting review' using errcode='23505';end if;
  return jsonb_build_object('state',r.state,'company_id',r.company_id);
 end if;
 if p_decision='approved' then
  if exists(select 1 from public.erp_company_access where user_id=r.applicant) then raise exception 'Existing access requires review' using errcode='23505';end if;
  c:=erp_private.provision_erp_tenant(r.request_id,r.applicant,r.legal_name,r.short_name,r.owner_name);
 end if;
 update erp_private.registration_requests set state=p_decision,reviewed_by=actor,reviewed_at=now(),review_reference=p_reference,company_id=c where request_id=p_request;
 -- Approval creates an unsubscribed tenant only. Trial is a separate action.
 return jsonb_build_object('state',p_decision,'company_id',c);
end $$;

create function public.erp_registration_status() returns jsonb language sql stable security invoker set search_path=pg_catalog return erp_private.registration_status();
create function public.erp_request_registration(p_legal text,p_short text,p_name text) returns jsonb language sql security invoker set search_path=pg_catalog return erp_private.request_registration(p_legal,p_short,p_name);
create function public.erp_registration_queue() returns jsonb language sql stable security invoker set search_path=pg_catalog return erp_private.registration_queue();
create function public.erp_review_registration(p_request uuid,p_decision text,p_reference text) returns jsonb language sql security invoker set search_path=pg_catalog return erp_private.review_registration(p_request,p_decision,p_reference);
do $acl$
declare f regprocedure;
begin
 foreach f in array array['erp_private.registration_status()'::regprocedure,'erp_private.request_registration(text,text,text)'::regprocedure,'erp_private.registration_queue()'::regprocedure,'erp_private.review_registration(uuid,text,text)'::regprocedure,'public.erp_registration_status()'::regprocedure,'public.erp_request_registration(text,text,text)'::regprocedure,'public.erp_registration_queue()'::regprocedure,'public.erp_review_registration(uuid,text,text)'::regprocedure] loop
 execute format('revoke all on function %s from public,anon,authenticated,service_role',f);
 execute format('grant execute on function %s to authenticated',f);
 end loop;
end $acl$;
commit;
