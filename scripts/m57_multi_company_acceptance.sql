-- Staging only: run as postgres after migration; all synthetic changes rolled back.
begin;
do $test$
declare u uuid; sid uuid; original integer; other uuid; other_sid uuid; additional integer; again integer; rows jsonb; attempt jsonb; today date:=(now() at time zone 'Asia/Dubai')::date; legal text:='M57 rollback '||gen_random_uuid();
begin
 select r.applicant,r.company_id,s.id into strict u,original,sid from erp_private.registration_requests r join auth.sessions s on s.user_id=r.applicant
 where r.state='approved' and erp_private.saas_session_entitled(r.applicant) and (s.not_after is null or s.not_after>now()) order by s.created_at desc limit 1;
 select r.applicant,s.id into strict other,other_sid from erp_private.registration_requests r join auth.sessions s on s.user_id=r.applicant where r.state='approved' and r.applicant<>u and (s.not_after is null or s.not_after>now()) order by s.created_at desc limit 1;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated','session_id',sid,'aal','aal2')::text,true);
 perform set_config('request.jwt.claim.sub',u::text,true);
 set local role authenticated;
 additional:=(public.erp_add_owned_company(legal,'M57 test')->>'company_id')::integer;
 again:=(public.erp_add_owned_company(legal,'M57 test')->>'company_id')::integer;
 if additional<>again then raise exception 'duplicate';end if;
 rows:=public.erp_my_company_catalog();
 if not exists(select 1 from jsonb_array_elements(rows) x where (x->>'id')::integer=additional and x->>'can_access'='false' and x->'subscription'->>'state'='unsubscribed') then raise exception 'pending company not listed or not locked';end if;
 if exists(select 1 from public.erp_company where id=additional) or public.erp_current_live_admin_session(additional) then raise exception 'unpaid company accessible';end if;
 if not public.erp_current_live_admin_session(original) then raise exception 'primary access lost';end if;
 reset role;
 attempt:=erp_private.stage_stripe_command('prepare',jsonb_build_object('user',u,'company',additional,'plan','standard','price','price_M57Test'));
 if (attempt->>'company_id')::integer<>additional then raise exception 'checkout wrong company';end if;
 begin
 perform erp_private.stage_stripe_command('prepare',jsonb_build_object('user',other,'company',additional,'plan','standard','price','price_M57Test'));
 raise exception 'other owner accepted';
 exception when others then if sqlerrm='other owner accepted' then raise;end if; end;
 perform erp_private.record_saas_paid_month(gen_random_uuid(),additional,'m57-rollback:'||gen_random_uuid(),39900,today);
 set local role authenticated;
 if not public.erp_current_live_admin_session(original) or not public.erp_current_live_admin_session(additional) or not exists(select 1 from public.erp_company where id=additional) then raise exception 'paid second company inaccessible';end if;
 reset role;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',other,'role','authenticated','session_id',other_sid,'aal','aal2')::text,true);
 perform set_config('request.jwt.claim.sub',other::text,true);
 set local role authenticated;
 if public.erp_current_live_admin_session(additional) or exists(select 1 from public.erp_company where id=additional) or exists(select 1 from jsonb_array_elements(public.erp_my_company_catalog()) x where (x->>'id')::integer=additional) then raise exception 'cross-owner disclosure';end if;
 reset role;
end $test$;
rollback;
select 'M57 rollback acceptance passed' as evidence;
