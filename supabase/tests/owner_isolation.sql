-- Requires a test owner with a verified MFA factor. Run manually in a seeded test database with an owner and another profile.
-- No customer content or identifiers are returned. The Solo check needs an active Solo account.
begin;
do $test$
declare owner_id uuid; solo_id uuid;
begin
  select owner_user_id into strict owner_id from private.gaptrack_service_config where singleton;
  select id into solo_id from public.gaptrack_profiles where id <> owner_id and active and deleted_at is null and subscription_plan='premium_solo' limit 1;
  perform set_config('request.jwt.claim.sub',owner_id::text,true);
  perform set_config('request.jwt.claims',json_build_object('sub',owner_id,'role','authenticated','aal','aal2')::text,true);
  set local role authenticated;
  if not public.gaptrack_session_allowed() then raise exception 'Seed a verified test owner first'; end if;
  if not private.gaptrack_is_service_owner() or private.gaptrack_has_team_access() or private.gaptrack_has_cloud_evidence_access() then raise exception 'owner guard'; end if;
  if not exists(select 1 from public.gaptrack_profiles where id <> auth.uid()) then raise exception 'admin profiles'; end if;
  if exists(select 1 from public.gaptrack_audit_sessions) then raise exception 'owner visibility public.gaptrack_audit_sessions'; end if;
  if exists(select 1 from public.gaptrack_evidence_files) then raise exception 'owner visibility public.gaptrack_evidence_files'; end if;
  if exists(select 1 from public.gaptrack_comments) then raise exception 'owner visibility public.gaptrack_comments'; end if;
  if exists(select 1 from public.gaptrack_mentions) then raise exception 'owner visibility public.gaptrack_mentions'; end if;
  if exists(select 1 from public.gaptrack_action_assignments) then raise exception 'owner visibility public.gaptrack_action_assignments'; end if;
  if exists(select 1 from public.gaptrack_evidence_reviews) then raise exception 'owner visibility public.gaptrack_evidence_reviews'; end if;
  if exists(select 1 from storage.objects where bucket_id in ('gaptrack-evidence','gaptrack-deletion-quarantine')) then raise exception 'owner visibility storage.objects'; end if;
  if exists(select 1 from public.gaptrack_my_work(1)) or exists(select 1 from public.gaptrack_team_list_members()) then raise exception 'collaboration'; end if;
  reset role;
  if solo_id is not null then
    perform set_config('request.jwt.claim.sub',solo_id::text,true);
    perform set_config('request.jwt.claims',json_build_object('sub',solo_id,'role','authenticated','aal','aal2')::text,true);
    set local role authenticated;
    if private.gaptrack_is_service_owner() or not private.gaptrack_has_cloud_evidence_access() or private.gaptrack_has_team_access() or not private.gaptrack_has_plan_access() then raise exception 'solo'; end if;
    reset role;
  end if;
end $test$;
rollback;
