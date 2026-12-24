begin;
-- Restores the former owner access. Only use for an approved rollback.
drop policy gaptrack_block_service_owner_data on public.gaptrack_audit_sessions;
drop policy gaptrack_block_service_owner_data on public.gaptrack_evidence_files;
drop policy gaptrack_block_service_owner_data on public.gaptrack_comments;
drop policy gaptrack_block_service_owner_data on public.gaptrack_mentions;
drop policy gaptrack_block_service_owner_data on public.gaptrack_action_assignments;
drop policy gaptrack_block_service_owner_data on public.gaptrack_evidence_reviews;
drop policy gaptrack_block_service_owner_data on storage.objects;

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
    or (select private.gaptrack_is_service_owner());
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
    or (select private.gaptrack_is_service_owner());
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
  if auth.uid() is null then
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
commit;
