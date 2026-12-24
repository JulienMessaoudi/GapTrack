-- Restrictive policies are combined with AND, including for existing permissive grants.
-- Leave profiles, billing, account management and backend service jobs unchanged.
create policy gaptrack_block_service_owner_data on public.gaptrack_audit_sessions
  as restrictive for all to authenticated
  using (not (select private.gaptrack_is_service_owner()))
  with check (not (select private.gaptrack_is_service_owner()));

create policy gaptrack_block_service_owner_data on public.gaptrack_evidence_files
  as restrictive for all to authenticated
  using (not (select private.gaptrack_is_service_owner()))
  with check (not (select private.gaptrack_is_service_owner()));

create policy gaptrack_block_service_owner_data on public.gaptrack_comments
  as restrictive for all to authenticated
  using (not (select private.gaptrack_is_service_owner()))
  with check (not (select private.gaptrack_is_service_owner()));

create policy gaptrack_block_service_owner_data on public.gaptrack_mentions
  as restrictive for all to authenticated
  using (not (select private.gaptrack_is_service_owner()))
  with check (not (select private.gaptrack_is_service_owner()));

create policy gaptrack_block_service_owner_data on public.gaptrack_action_assignments
  as restrictive for all to authenticated
  using (not (select private.gaptrack_is_service_owner()))
  with check (not (select private.gaptrack_is_service_owner()));

create policy gaptrack_block_service_owner_data on public.gaptrack_evidence_reviews
  as restrictive for all to authenticated
  using (not (select private.gaptrack_is_service_owner()))
  with check (not (select private.gaptrack_is_service_owner()));

create policy gaptrack_block_service_owner_data on storage.objects
  as restrictive for all to authenticated
  using (bucket_id not in ('gaptrack-evidence', 'gaptrack-deletion-quarantine') or not (select private.gaptrack_is_service_owner()))
  with check (bucket_id not in ('gaptrack-evidence', 'gaptrack-deletion-quarantine') or not (select private.gaptrack_is_service_owner()));

-- Also cover SECURITY DEFINER collaboration routines that rely on team access.
CREATE OR REPLACE FUNCTION private.gaptrack_has_cloud_evidence_access()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select
    exists (
      select 1
      from public.gaptrack_profiles as profile
      where profile.id = (select auth.uid())
        and profile.active is true
        and profile.deleted_at is null
        and profile.subscription_plan in ('premium_solo', 'premium_team')
    )
    and not (select private.gaptrack_is_service_owner());
$function$;

CREATE OR REPLACE FUNCTION private.gaptrack_has_team_access()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select
    exists (
      select 1
      from public.gaptrack_profiles as profile
      where profile.id = (select auth.uid())
        and profile.active is true
        and profile.deleted_at is null
        and profile.subscription_plan = 'premium_team'
    )
    and not (select private.gaptrack_is_service_owner());
$function$;

CREATE OR REPLACE FUNCTION public.gaptrack_mark_mention_read(p_mention_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_updated boolean := false;
begin
  if auth.uid() is null or (select private.gaptrack_is_service_owner()) then
    return false;
  end if;

  update public.gaptrack_mentions
  set read_at = coalesce(read_at, now())
  where id = p_mention_id
    and mentioned_user_id = auth.uid()
    and group_id = (select private.gaptrack_current_group_id());

  v_updated := found;
  return v_updated;
end;
$function$;
