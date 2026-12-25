-- Only for disposable PostgreSQL. Reproduce the dependent service function.
create role service_role nologin;
alter table gaptrack_comments alter column id set default gen_random_uuid();
alter table gaptrack_mentions alter column id set default gen_random_uuid();
alter table gaptrack_mentions add unique(comment_id,mentioned_user_id);
CREATE OR REPLACE FUNCTION public.gaptrack_service_update_user_profile(actor_user_id uuid, target_user_id uuid, next_role text DEFAULT NULL::text, next_plan text DEFAULT NULL::text, next_active boolean DEFAULT NULL::boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor public.gaptrack_profiles%rowtype;
  target public.gaptrack_profiles%rowtype;
  normalized_role text;
  normalized_plan text;
  resulting_role text;
  resulting_plan text;
  resulting_active boolean;
  remaining_group_admins bigint;
begin

  if actor_user_id is null or target_user_id is null then
    raise exception 'INVALID_INPUT';
  end if;

  if not exists (
    select 1
    from private.gaptrack_service_config as config
    where config.singleton is true
      and config.owner_user_id = actor_user_id
  ) then
    raise exception 'NOT_ALLOWED';
  end if;

  select profile.*
  into actor
  from public.gaptrack_profiles as profile
  where profile.id = actor_user_id
    and profile.deleted_at is null
    and profile.active is true
  limit 1;

  if actor.id is null then
    raise exception 'ACTOR_INACTIVE';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(
      'gaptrack-profile:' || target_user_id::text,
      0::bigint
    )
  );

  select profile.*
  into target
  from public.gaptrack_profiles as profile
  where profile.id = target_user_id
    and profile.deleted_at is null
  for update;

  if target.id is null then
    raise exception 'PROFILE_NOT_FOUND';
  end if;

  normalized_role :=
    nullif(pg_catalog.lower(pg_catalog.btrim(next_role)), '');

  normalized_plan :=
    nullif(pg_catalog.lower(pg_catalog.btrim(next_plan)), '');

  -- Protection du propriétaire GapTrack
  if exists (
    select 1
    from private.gaptrack_service_config as config
    where config.singleton is true
      and config.owner_user_id = target.id
  )
  and (
    normalized_role is not null
    or next_active is not null
  )
  then
    raise exception 'OWNER_ACCOUNT_PROTECTED';
  end if;

  if normalized_role is not null
     and normalized_role not in (
       'admin',
       'auditor',
       'contributor',
       'viewer'
     )
  then
    raise exception 'INVALID_ROLE';
  end if;

  if normalized_plan is not null
     and normalized_plan not in (
       'free',
       'premium_solo',
       'premium_team'
     )
  then
    raise exception 'INVALID_PLAN';
  end if;

  resulting_role :=
    coalesce(normalized_role, target.role);

  resulting_plan :=
    coalesce(normalized_plan, target.subscription_plan);

  resulting_active :=
    coalesce(next_active, target.active);

  if target.role = 'admin'
     and target.active is true
     and (
       resulting_role <> 'admin'
       or resulting_active is false
     )
  then

    if nullif(pg_catalog.btrim(target.group_id), '') is null then
      raise exception 'ADMIN_WITHOUT_GROUP_REQUIRES_MANUAL_REVIEW';
    end if;

    perform pg_catalog.pg_advisory_xact_lock(
      pg_catalog.hashtextextended(
        'gaptrack-admin-group:' || target.group_id,
        0::bigint
      )
    );

    select count(*)
    into remaining_group_admins
    from public.gaptrack_profiles as profile
    where profile.group_id = target.group_id
      and profile.id <> target.id
      and profile.role = 'admin'
      and profile.active is true
      and profile.deleted_at is null;

    if remaining_group_admins = 0 then
      raise exception 'LAST_GROUP_ADMIN';
    end if;

  end if;

  update public.gaptrack_profiles
  set
    role = resulting_role,
    subscription_plan = resulting_plan,
    active = resulting_active,
    updated_at = pg_catalog.now()
  where id = target.id;

  return pg_catalog.jsonb_build_object(
    'ok', true,
    'id', target.id,
    'email', target.email,
    'role', resulting_role,
    'subscription_plan', resulting_plan,
    'active', resulting_active
  );

end;
$function$;
revoke all on function public.gaptrack_service_update_user_profile(uuid,uuid,text,text,boolean)
 from public, anon, authenticated;
grant execute on function public.gaptrack_service_update_user_profile(uuid,uuid,text,text,boolean) to service_role;
