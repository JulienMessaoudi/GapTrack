-- Restore the previous app and clear the quarantine via the Storage API first.
begin;
do $$ begin
  if exists(select from storage.objects where bucket_id='gaptrack-scan-quarantine') then
    raise exception 'quarantine must be empty';
  end if;
end $$;
drop policy scan_final_update on storage.objects;
drop policy scan_final_insert on storage.objects;
drop policy scan_quarantine_private on storage.objects;
drop function public.gaptrack_expired_scan_keys();
drop function public.gaptrack_scan_context();
drop function public.gaptrack_scan_enabled();
drop function private.evidence_scan_enabled();
drop table private.evidence_scan_settings;
update storage.buckets set file_size_limit=52428800 where id='gaptrack-evidence';
-- Remove the empty private bucket separately via the Storage API.
commit;
