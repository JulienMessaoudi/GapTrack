begin;
do $$
begin
  if has_function_privilege('authenticated','public.gaptrack_expired_scan_keys()','execute') then raise exception 'unexpected purge permission'; end if;
  if not exists (select from storage.buckets where id='gaptrack-scan-quarantine' and not public and file_size_limit=10485760) then raise exception 'invalid bucket'; end if;
  if (select count(*) from pg_policies where schemaname='storage' and tablename='objects' and policyname in ('scan_quarantine_private','scan_final_insert','scan_final_update') and permissive='RESTRICTIVE') <> 3 then raise exception 'missing restrictive policies'; end if;
end $$;
update private.evidence_scan_settings set enabled=true where singleton;
set local role authenticated;
do $$
begin
  if not public.gaptrack_scan_enabled() then raise exception 'switch not visible'; end if;
  if public.gaptrack_scan_context() is not null then raise exception 'missing identity accepted'; end if;
end $$;
reset role;
select 'ok' as result;
rollback;
