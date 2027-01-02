-- M66: reviewed SQL candidate; generate a numbered migration via Supabase CLI
-- before deployment. Run only against the intended release database after validation.
-- Changes two exact guard expressions; preserves all other logic/permissions.
DO $m66$
DECLARE
  f record;
  old_definition text;
  new_definition text;
BEGIN
  FOR f IN SELECT * FROM (VALUES
    ('erp_private.quote_guard()', 'jsonb_array_length(new.lines) not between 1 and 200', 'jsonb_array_length(new.lines) not between 1 and 700', 'Enter 1 to 200 quotation items', 'Enter 1 to 700 quotation items'),
    ('erp_private.invoice_guard()', 'jsonb_array_length(new.inputs) not between 1 and 200', 'jsonb_array_length(new.inputs) not between 1 and 700', 'Enter 1 to 200 items', 'Enter 1 to 700 items')
  ) AS m(signature, old_limit, new_limit, old_error, new_error)
  LOOP
    old_definition := pg_get_functiondef(to_regprocedure(f.signature));
    IF old_definition IS NULL
      OR (length(old_definition)-length(replace(old_definition,f.old_limit,'')))/length(f.old_limit) <> 1
      OR (length(old_definition)-length(replace(old_definition,f.old_error,'')))/length(f.old_error) <> 1
    THEN
      RAISE EXCEPTION 'M66 guard precondition failed for %', f.signature;
    END IF;
    new_definition := replace(replace(old_definition,f.old_limit,f.new_limit),f.old_error,f.new_error);
    EXECUTE new_definition;
    IF pg_get_functiondef(to_regprocedure(f.signature)) IS DISTINCT FROM new_definition THEN
      RAISE EXCEPTION 'M66 guard verification failed for %', f.signature;
    END IF;
  END LOOP;
END
$m66$;
