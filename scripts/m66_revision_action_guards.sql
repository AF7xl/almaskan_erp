-- M66 reviewed candidate; not applied to hosted database.
-- Preserve original functions, security and grants. Serialise conversion/revision on the same estimate.
-- Existing linked quotation remains idempotently retrievable; reject new conversion of superseded estimate.
DO $m66$
DECLARE f record; old_definition text; new_definition text;
BEGIN
  FOR f IN SELECT * FROM (VALUES
    ($patch$erp_private.convert_project_estimate(integer,uuid,uuid,boolean)$patch$, $patch$where id=p_estimate and company_id=p_company and project_id=p_project;$patch$, $patch$where id=p_estimate and company_id=p_company and project_id=p_project for update;$patch$),
    ($patch$erp_private.convert_project_estimate(integer,uuid,uuid,boolean)$patch$, $patch$ if found then return existing;end if;
 if e.selling_fils<=0$patch$, $patch$ if found then return existing;end if;
 if exists(select 1 from public.erp_project_estimates where previous_id=e.id and company_id=p_company and project_id=p_project) then raise exception 'Convert latest estimate only' using errcode='22023';end if;
 if e.selling_fils<=0$patch$),
    ($patch$erp_private.save_project_estimate(integer,uuid,uuid,uuid,text,text,jsonb)$patch$, $patch$where id=p_previous and company_id=p_company and project_id=p_project;$patch$, $patch$where id=p_previous and company_id=p_company and project_id=p_project for update;$patch$)
  ) AS m(signature, old_text, new_text)
  LOOP
    old_definition:=pg_get_functiondef(to_regprocedure(f.signature));
    IF old_definition IS NULL OR
      (length(old_definition)-length(replace(old_definition,f.old_text,'')))/length(f.old_text)<>1
    THEN RAISE EXCEPTION 'M66 precondition failed for %', f.signature; END IF;
    new_definition:=replace(old_definition,f.old_text,f.new_text);
    EXECUTE new_definition;
    IF pg_get_functiondef(to_regprocedure(f.signature)) IS DISTINCT FROM new_definition
    THEN RAISE EXCEPTION 'M66 verification failed for %', f.signature; END IF;
  END LOOP;
END
$m66$;
-- Restrictive policies supplement, never replace, current membership policies.
-- Keep effective approved revision writable until a newer revision is approved.
CREATE POLICY m66_variation_lpo_current_insert ON public.erp_variation_lpos AS RESTRICTIVE
FOR INSERT TO authenticated WITH CHECK (exists (
    select 1 from public.erp_quotes q
    where q.id=erp_variation_lpos.quote_id
    and q.company_id=erp_variation_lpos.company_id
    and q.kind='variation'
    and (
      (q.status='issued' and not exists (
        select 1 from public.erp_quotes newer
        where newer.company_id=q.company_id and newer.project_id=q.project_id
        and newer.family_id=q.family_id and newer.revision>q.revision
      ))
      or (q.status='approved' and not exists (
        select 1 from public.erp_quotes newer
        where newer.company_id=q.company_id and newer.project_id=q.project_id
        and newer.family_id=q.family_id and newer.revision>q.revision and newer.status='approved'
      ))
    )
  ));
CREATE POLICY m66_variation_lpo_current_update ON public.erp_variation_lpos AS RESTRICTIVE
FOR UPDATE TO authenticated USING (exists (
    select 1 from public.erp_quotes q
    where q.id=erp_variation_lpos.quote_id
    and q.company_id=erp_variation_lpos.company_id
    and q.kind='variation'
    and (
      (q.status='issued' and not exists (
        select 1 from public.erp_quotes newer
        where newer.company_id=q.company_id and newer.project_id=q.project_id
        and newer.family_id=q.family_id and newer.revision>q.revision
      ))
      or (q.status='approved' and not exists (
        select 1 from public.erp_quotes newer
        where newer.company_id=q.company_id and newer.project_id=q.project_id
        and newer.family_id=q.family_id and newer.revision>q.revision and newer.status='approved'
      ))
    )
  )) WITH CHECK (exists (
    select 1 from public.erp_quotes q
    where q.id=erp_variation_lpos.quote_id
    and q.company_id=erp_variation_lpos.company_id
    and q.kind='variation'
    and (
      (q.status='issued' and not exists (
        select 1 from public.erp_quotes newer
        where newer.company_id=q.company_id and newer.project_id=q.project_id
        and newer.family_id=q.family_id and newer.revision>q.revision
      ))
      or (q.status='approved' and not exists (
        select 1 from public.erp_quotes newer
        where newer.company_id=q.company_id and newer.project_id=q.project_id
        and newer.family_id=q.family_id and newer.revision>q.revision and newer.status='approved'
      ))
    )
  ));
