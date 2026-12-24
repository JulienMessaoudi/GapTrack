-- Staged deployment. No change to existing upload routes until explicit activation.
create table private.evidence_scan_settings (
  singleton boolean primary key default true check(singleton),
  enabled boolean not null default false
);
alter table private.evidence_scan_settings enable row level security;
revoke all on private.evidence_scan_settings from public, anon, authenticated;
insert into private.evidence_scan_settings default values;

create function private.evidence_scan_enabled() returns boolean
language sql stable security definer set search_path='' as $$
 select coalesce((select enabled from private.evidence_scan_settings where singleton),true);
$$;
create function public.gaptrack_scan_enabled() returns boolean
language sql stable security invoker set search_path='' as $$
 select private.evidence_scan_enabled();
$$;
revoke all on function private.evidence_scan_enabled(), public.gaptrack_scan_enabled() from public, anon;
grant execute on function private.evidence_scan_enabled(), public.gaptrack_scan_enabled() to authenticated;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('gaptrack-scan-quarantine','gaptrack-scan-quarantine',false,10485760,array['application/octet-stream']);
update storage.buckets set file_size_limit=10485760 where id='gaptrack-evidence';

create policy scan_quarantine_private on storage.objects as restrictive for all to authenticated,anon
 using (bucket_id <> 'gaptrack-scan-quarantine')
 with check (bucket_id <> 'gaptrack-scan-quarantine');

create policy scan_final_insert on storage.objects as restrictive for insert to authenticated
 with check (bucket_id <> 'gaptrack-evidence' or not (select private.evidence_scan_enabled()));
create policy scan_final_update on storage.objects as restrictive for update to authenticated
 using (bucket_id <> 'gaptrack-evidence' or not (select private.evidence_scan_enabled()))
 with check (bucket_id <> 'gaptrack-evidence' or not (select private.evidence_scan_enabled()));

-- Reuse the real caller's MFA, role and membership instead of accepting a scope from the browser.
create function public.gaptrack_scan_context() returns jsonb
language sql stable security invoker set search_path='' as $$
 select case when private.evidence_scan_enabled() and private.gaptrack_mfa_satisfied()
   and private.gaptrack_is_active() and not private.gaptrack_is_service_owner()
   and (private.gaptrack_current_subscription_plan()='premium_solo'
     or (private.gaptrack_has_team_access() and private.gaptrack_current_role() in ('admin','auditor','contributor')))
 then jsonb_build_object('uid',auth.uid(),'scope',case when private.gaptrack_current_subscription_plan()='premium_solo'
   then auth.uid()::text else private.gaptrack_current_group_id() end) end;
$$;
revoke all on function public.gaptrack_scan_context() from public,anon;
grant execute on function public.gaptrack_scan_context() to authenticated;

create function public.gaptrack_expired_scan_keys() returns table(name text)
language sql stable security invoker set search_path='' as $$
 select o.name from storage.objects o where bucket_id='gaptrack-scan-quarantine'
 and created_at < now() - interval '24 hours' order by created_at limit 100;
$$;
revoke all on function public.gaptrack_expired_scan_keys() from public,anon,authenticated;
grant execute on function public.gaptrack_expired_scan_keys() to service_role;
notify pgrst,'reload schema';
