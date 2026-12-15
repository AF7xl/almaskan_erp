begin;
-- Widen the validated palette without changing existing preferences or snapshots.
alter table public.erp_document_designs add constraint erp_document_designs_palette_check check(accent in (12920103,8465465,7347525,2183033,2377901,4405409,4150896,2316619,554317,553590,5464359,3355443,1381653,4674921,6900007,9131308,10500896,7419530,6371671,10627424));
alter table public.erp_document_designs drop constraint erp_document_designs_accent_check;
notify pgrst, 'reload schema';
commit;