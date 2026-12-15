-- M20A: preference and immutable issued-document design snapshots.
begin;
create table public.erp_document_designs(
 company_id integer not null references public.erp_company(id),
 kind text not null check(kind in ('quotation','variation','invoice','tax_invoice','lpo','receipt','statement')),
 preset text not null check(preset in ('classic','modern','minimal','corporate','traditional')),
 accent integer not null check(accent in (12920103,2183033,3355443,2316619,6900007)),
 revision integer not null default 1 check(revision>0),
 primary key(company_id,kind)
);
-- Use a small approved palette in v1, not arbitrary CSS or coordinates.
alter table public.erp_document_designs enable row level security;
revoke all on public.erp_document_designs from public,anon,authenticated,service_role;
grant select,insert on public.erp_document_designs to authenticated;
grant update(preset,accent,revision) on public.erp_document_designs to authenticated;
create policy design_read on public.erp_document_designs for select to authenticated using(public.erp_current_live_admin_session(company_id));
create policy design_insert on public.erp_document_designs for insert to authenticated with check(public.erp_current_live_admin_session(company_id) and revision=1);
create policy design_update on public.erp_document_designs for update to authenticated using(public.erp_current_live_admin_session(company_id)) with check(public.erp_current_live_admin_session(company_id));
create function erp_private.check_design_revision() returns trigger language plpgsql set search_path=pg_catalog as $$
begin
 if new.revision<>old.revision+1 then raise exception 'Stale design revision' using errcode='22023';end if;
 return new;
end $$;
revoke all on function erp_private.check_design_revision() from public,anon,authenticated,service_role;
create trigger design_revision before update on public.erp_document_designs for each row execute function erp_private.check_design_revision();

create table public.erp_document_design_snapshots(
 company_id integer not null references public.erp_company(id),
 kind text not null check(kind in ('quotation','variation','invoice','tax_invoice','lpo','receipt')),
 document_id uuid not null,
 design jsonb not null,
 primary key(company_id,kind,document_id)
);
alter table public.erp_document_design_snapshots enable row level security;
revoke all on public.erp_document_design_snapshots from public,anon,authenticated,service_role;
grant select on public.erp_document_design_snapshots to authenticated;
create policy design_snapshot_read on public.erp_document_design_snapshots for select to authenticated using(public.erp_current_live_admin_session(company_id));
-- Capture only newly issued documents. No updates to financial rows or prior
-- snapshots; this is a separate presentation-only register.
create function erp_private.capture_document_design() returns trigger language plpgsql security definer set search_path=pg_catalog as $$
declare k text; p public.erp_document_designs%rowtype;
begin
 if tg_table_name='erp_receipts' then
   k:='receipt';
 elsif tg_table_name='erp_project_lpos' then
   if new.direction<>'issued' or new.status<>'recorded' then return new; end if;
   k:='lpo';
 else
   if new.status<>'issued' then return new;end if;
   if tg_op='UPDATE' then
     if old.status is distinct from 'draft' then return new;end if;
   end if;
   k:=new.kind;
 end if;
 if k not in ('quotation','variation','invoice','tax_invoice','lpo','receipt') then return new;end if;
 select * into p from public.erp_document_designs where company_id=new.company_id and kind=k;
 insert into public.erp_document_design_snapshots(company_id,kind,document_id,design)
 values(new.company_id,k,new.id,jsonb_build_object('version',1,'preset',coalesce(p.preset,'classic'),'accent',coalesce(p.accent,12920103)))
 on conflict do nothing;
 return new;
end $$;
revoke all on function erp_private.capture_document_design() from public,anon,authenticated,service_role;
create trigger capture_quote_design after insert or update of status on public.erp_quotes for each row execute function erp_private.capture_document_design();
create trigger capture_invoice_design after insert or update of status on public.erp_invoices for each row execute function erp_private.capture_document_design();
create trigger capture_lpo_design after insert on public.erp_project_lpos for each row execute function erp_private.capture_document_design();
create trigger capture_receipt_design after insert on public.erp_receipts for each row execute function erp_private.capture_document_design();
notify pgrst, 'reload schema';
commit;
