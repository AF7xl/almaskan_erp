
begin;
alter table public.erp_quotes add column section_headers jsonb not null default '[]'::jsonb;
alter table public.erp_invoices add column section_headers jsonb not null default '[]'::jsonb;
create function erp_private.guard_document_section_headers() returns trigger
language plpgsql security invoker set search_path='' as $$
declare h jsonb; pos integer; previous_pos integer:=-1;
begin
 if tg_op='UPDATE' then
   if (old.status<>'draft' or new.status<>'draft') and new.section_headers is distinct from old.section_headers then
     raise exception 'Save section headings in the draft; issued headings are immutable';
   end if;
 end if;
 if jsonb_typeof(new.section_headers) is distinct from 'array' then raise exception 'Invalid section headings'; end if;
 if jsonb_array_length(new.section_headers)>200 then raise exception 'Maximum 200 section headings'; end if;
 if new.kind='tax_invoice' and jsonb_array_length(new.section_headers)>0 then raise exception 'Tax invoice uses its percentage description'; end if;
 for h in select value from jsonb_array_elements(new.section_headers) loop
   if jsonb_typeof(h) is distinct from 'object' or jsonb_typeof(h->'text') is distinct from 'string'
       or length(trim(h->>'text')) not between 1 and 200
       or jsonb_typeof(h->'before') is distinct from 'number'
       or coalesce(h->>'before','') !~ '^[0-9]{1,3}$'
       or (h-'text'-'before')<>'{}'::jsonb then raise exception 'Invalid section heading'; end if;
   pos:=(h->>'before')::integer;
   if pos<previous_pos or pos>jsonb_array_length(new.lines) then raise exception 'Invalid section heading position'; end if;
   previous_pos:=pos;
 end loop;
 return new;
end;
$$;
revoke all on function erp_private.guard_document_section_headers() from public,anon,authenticated;
create trigger zz_erp_section_headers_guard before insert or update on public.erp_quotes for each row execute function erp_private.guard_document_section_headers();
create trigger zz_erp_section_headers_guard before insert or update on public.erp_invoices for each row execute function erp_private.guard_document_section_headers();
grant insert(section_headers),update(section_headers) on public.erp_quotes,public.erp_invoices to authenticated;
commit;