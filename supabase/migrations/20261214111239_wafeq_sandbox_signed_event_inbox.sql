begin;
create table public.erp_wafeq_sandbox_events(
 event_id text primary key check(event_id ~ '^evt_[A-Za-z0-9_-]{1,160}$'),
 body_sha256 text not null check(body_sha256 ~ '^[a-f0-9]{64}$'),
 event_type text not null check(event_type in ('document.sent','document.status','document.reported')),
 is_test boolean not null,
 created_at timestamptz not null,
 received_at timestamptz not null default now(),
 synthetic_source_id uuid references public.erp_wafeq_erp_test(source_id),
 grant_id text,
 status_hint text check(status_hint in ('queued','sending','retrying','sent','received_by_ap','forwarded','delivered_confirmed','rejected','failed','attention_required','not_applicable','delivered','REPORTED','NOT_COMPLIANT','FAILED','WITHDRAWN')),
 check((is_test and synthetic_source_id is null and grant_id is null) or (not is_test and synthetic_source_id is not null and grant_id is not null)),
 check(is_test or event_type <> 'document.reported')
);
create index erp_wafeq_sandbox_events_source_idx on public.erp_wafeq_sandbox_events(synthetic_source_id,created_at desc,event_id desc);
alter table public.erp_wafeq_sandbox_events enable row level security;
revoke all on public.erp_wafeq_sandbox_events from public,anon,authenticated,service_role;
grant select,insert on public.erp_wafeq_sandbox_events to service_role;
commit;
