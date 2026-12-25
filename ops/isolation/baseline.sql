-- Disposable fixture only. Schema projection, 2026-12-25. Never deploy.
create role authenticated nologin nobypassrls;
create role anon nologin nobypassrls;
create schema auth;
create schema private;
create schema storage;
grant usage on schema auth, private, storage to authenticated;
create table auth.mfa_factors(user_id uuid,status text);
create function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('fixture.uid',true),'')::uuid
$$;
create function auth.jwt() returns jsonb language sql stable as $$
 select jsonb_build_object('aal',current_setting('fixture.aal',true))
$$;
create function storage.foldername(text) returns text[] language sql immutable as $$
 select (string_to_array($1,'/'))[1:array_length(string_to_array($1,'/'),1)-1]
$$;
create table private.evidence_scan_settings(singleton bool, enabled bool);
insert into private.evidence_scan_settings values(true,false);

create table private.gaptrack_bin (
  ticket uuid,
  audit_id text,
  control_id text,
  item_id text,
  item jsonb,
  was_validated bool,
  removed_by uuid,
  removed_at timestamptz,
  restored_at timestamptz,
  restored_by uuid
);
alter table private.gaptrack_bin enable row level security;

create table private.gaptrack_proof_guard (
  audit_id text,
  control_id text,
  item_id text,
  author uuid,
  validated bool
);
alter table private.gaptrack_proof_guard enable row level security;

create table private.gaptrack_service_config (
  singleton bool,
  owner_user_id uuid
);
alter table private.gaptrack_service_config enable row level security;

create table public.gaptrack_action_assignments (
  audit_session_id text,
  control_id text,
  group_id text,
  assignee_user_id uuid,
  assigned_by_user_id uuid,
  owner_label text,
  due_on date,
  priority text,
  title text,
  detail text,
  control_ref text,
  control_domain text,
  control_status numeric,
  is_open bool,
  created_at timestamptz,
  updated_at timestamptz
);
alter table public.gaptrack_action_assignments enable row level security;
grant select on public.gaptrack_action_assignments to authenticated;

create table public.gaptrack_audit_sessions (
  id text,
  owner_user_id uuid,
  session jsonb,
  state jsonb,
  created_at timestamptz,
  updated_at timestamptz,
  group_id text
);
alter table public.gaptrack_audit_sessions enable row level security;
grant select, update, delete, insert on public.gaptrack_audit_sessions to authenticated;

create table public.gaptrack_comments (
  id uuid,
  group_id text,
  audit_session_id text,
  entity_type text,
  entity_id text,
  control_id text,
  author_user_id uuid,
  body text,
  created_at timestamptz,
  updated_at timestamptz,
  deleted_at timestamptz,
  author_name text,
  author_email text
);
alter table public.gaptrack_comments enable row level security;
grant select on public.gaptrack_comments to authenticated;

create table public.gaptrack_evidence_files (
  id uuid,
  owner_user_id uuid,
  audit_session_id text,
  control_id text,
  filename text,
  mime_type text,
  size_bytes int8,
  storage_bucket text,
  storage_path text,
  note text,
  created_at timestamptz,
  group_id text
);
alter table public.gaptrack_evidence_files enable row level security;
grant select, update, delete, insert on public.gaptrack_evidence_files to authenticated;

create table public.gaptrack_evidence_reviews (
  audit_session_id text,
  control_id text,
  group_id text,
  status text,
  control_ref text,
  control_domain text,
  requested_by_user_id uuid,
  requested_at timestamptz,
  reviewed_by_user_id uuid,
  reviewed_at timestamptz,
  created_at timestamptz,
  updated_at timestamptz
);
alter table public.gaptrack_evidence_reviews enable row level security;
grant select on public.gaptrack_evidence_reviews to authenticated;

create table public.gaptrack_mentions (
  id uuid,
  comment_id uuid,
  group_id text,
  mentioned_user_id uuid,
  created_at timestamptz,
  read_at timestamptz
);
alter table public.gaptrack_mentions enable row level security;
grant select on public.gaptrack_mentions to authenticated;

create table public.gaptrack_profiles (
  id uuid,
  email text,
  name text,
  organization text,
  role text,
  subscription_plan text,
  created_at timestamptz,
  updated_at timestamptz,
  active bool,
  created_by_user_id uuid,
  created_by_email text,
  group_id text,
  group_name text,
  deleted_at timestamptz,
  deleted_by_user_id uuid,
  free_expires_at timestamptz
);
alter table public.gaptrack_profiles enable row level security;
grant select, insert on public.gaptrack_profiles to authenticated;

create table storage.objects (
  bucket_id text,name text
);
alter table storage.objects enable row level security;
grant select, update, delete, insert on storage.objects to authenticated;

set check_function_bodies = off;
CREATE OR REPLACE FUNCTION private.gaptrack_current_group_id()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(
    nullif(profile.group_id, ''),
    'group-' || profile.id::text
  )
  from public.gaptrack_profiles as profile
  where profile.id = (select auth.uid())
    and profile.active is true
    and profile.deleted_at is null
  limit 1;
$function$;

CREATE OR REPLACE FUNCTION private.gaptrack_current_role()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select profile.role::text
  from public.gaptrack_profiles as profile
  where profile.id = (select auth.uid())
    and profile.active is true
    and profile.deleted_at is null
  limit 1;
$function$;

CREATE OR REPLACE FUNCTION private.gaptrack_current_subscription_plan()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select profile.subscription_plan::text
  from public.gaptrack_profiles as profile
  where profile.id = (select auth.uid())
    and profile.active is true
    and profile.deleted_at is null
  limit 1;
$function$;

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

CREATE OR REPLACE FUNCTION private.gaptrack_has_plan_access()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1
    from public.gaptrack_profiles as profile
    where profile.id = (select auth.uid())
      and profile.active is true
      and profile.deleted_at is null
      and (
        profile.subscription_plan in (
          'premium_solo',
          'premium_team'
        )
        or (
          profile.subscription_plan = 'free'
          and profile.free_expires_at is not null
          and profile.free_expires_at > pg_catalog.now()
        )
      )
  );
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

CREATE OR REPLACE FUNCTION private.gaptrack_is_active()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1
    from public.gaptrack_profiles as profile
    where profile.id = (select auth.uid())
      and profile.active is true
      and profile.deleted_at is null
  );
$function$;

CREATE OR REPLACE FUNCTION private.gaptrack_is_service_owner()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1
    from private.gaptrack_service_config config
    where config.singleton = true
      and config.owner_user_id = auth.uid()
  );
$function$;

CREATE OR REPLACE FUNCTION private.gaptrack_mfa_satisfied()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with session_state as (
    select auth.uid() as uid,
      coalesce(auth.jwt()->>'aal' = 'aal2',false) as strong,
      private.gaptrack_is_service_owner() or
        coalesce(private.gaptrack_current_role() = 'admin',false) as privileged,
      exists (select 1 from auth.mfa_factors f
              where f.user_id = auth.uid() and f.status = 'verified') as enrolled
  )
  select uid is not null and
    (case when privileged or enrolled then strong and enrolled else true end)
  from session_state;
$function$;

CREATE OR REPLACE FUNCTION private.gaptrack_user_id_belongs_to_current_group(target_user_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select exists (
    select 1
    from public.gaptrack_profiles as profile
    where profile.id::text = target_user_id
      and profile.group_id =
        (select private.gaptrack_current_group_id())
  );
$function$;

CREATE OR REPLACE FUNCTION private.gt_file_visible(path text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select private.gt_visible(split_part(path,'/',2),split_part(path,'/',3),left(split_part(path,'/',4),36))
 and not exists(select from public.gaptrack_evidence_files e where e.storage_path=path
   and not private.gt_visible(e.audit_session_id,e.control_id,e.id::text));
$function$;

CREATE OR REPLACE FUNCTION private.gt_visible(a text, c text DEFAULT ''::text, i text DEFAULT ''::text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select not exists(select 1 from private.gaptrack_bin b where b.audit_id=a and b.restored_at is null
   and (b.item_id='' or (b.control_id=c and b.item_id=i)));
$function$;

CREATE OR REPLACE FUNCTION private.evidence_scan_enabled()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select coalesce((select enabled from private.evidence_scan_settings where singleton),true);
$function$;

CREATE OR REPLACE FUNCTION private.gaptrack_guard_assignment_roles()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_group_id text;
  v_control_id text;
  v_plan jsonb;
  v_assignee_text text;
  v_assignee uuid;
begin
  if auth.uid() is null then
    return new;
  end if;

  v_group_id := (select private.gaptrack_current_group_id());

  for v_control_id, v_plan in
    select key, value
    from jsonb_each(coalesce(new.state->'plans', '{}'::jsonb))
  loop
    v_assignee_text := nullif(btrim(coalesce(v_plan->>'assigneeUserId', '')), '');
    if v_assignee_text is null then
      continue;
    end if;

    -- Existing assignments are historical, including inactive members.
    if tg_op = 'UPDATE' and new.id = old.id
       and new.owner_user_id is not distinct from old.owner_user_id
       and new.group_id is not distinct from old.group_id
       and old.state->'plans'->v_control_id->>'assigneeUserId' = v_plan->>'assigneeUserId' then
      continue;
    end if;

    begin
      v_assignee := v_assignee_text::uuid;
    exception when invalid_text_representation then
      raise exception using errcode = '22023', message = 'INVALID_ASSIGNEE';
    end;

    if not exists (
      select 1
      from public.gaptrack_profiles as profile
      where profile.id = v_assignee
        and profile.active is true
        and profile.deleted_at is null
        and profile.role in ('admin', 'auditor', 'contributor')
        and coalesce(nullif(profile.group_id, ''), 'group-' || profile.id::text) = v_group_id
    ) then
      raise exception using errcode = '42501', message = 'ASSIGNEE_ROLE_REQUIRED';
    end if;
  end loop;

  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.gaptrack_admin_delete_user_profile(target_user_id uuid DEFAULT NULL::uuid, target_email text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  actor public.gaptrack_profiles%rowtype;
  target public.gaptrack_profiles%rowtype;
  actor_is_owner boolean := false;
  actor_can_delete boolean := false;
  remaining_group_admins bigint;
  normalized_email text;
  deleted_timestamp timestamptz;
begin
  if not private.gaptrack_mfa_satisfied() then
    raise exception 'MFA_REQUIRED' using errcode = '42501';
  end if;
  if target_user_id is null
     and nullif(pg_catalog.btrim(target_email), '') is null
  then
    raise exception 'INVALID_TARGET';
  end if;

  normalized_email := nullif(
    pg_catalog.lower(pg_catalog.btrim(target_email)),
    ''
  );

  select profile.*
    into actor
  from public.gaptrack_profiles as profile
  where profile.id = auth.uid()
    and profile.deleted_at is null
    and profile.active is true
  limit 1;

  if actor.id is null then
    raise exception 'ACTOR_INACTIVE';
  end if;

  actor_is_owner := exists (
    select 1
    from private.gaptrack_service_config as config
    where config.singleton is true
      and config.owner_user_id = actor.id
  );

  select profile.id
    into target_user_id
  from public.gaptrack_profiles as profile
  where profile.deleted_at is null
    and (
      target_user_id is null
      or profile.id = target_user_id
    )
    and (
      normalized_email is null
      or pg_catalog.lower(profile.email) = normalized_email
    )
  limit 1;

  if target_user_id is null then
    return jsonb_build_object(
      'deleted', false,
      'reason', 'not_found'
    );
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
    return jsonb_build_object(
      'deleted', false,
      'reason', 'not_found'
    );
  end if;

  if target.id = actor.id then
    raise exception 'SELF_DELETE_NOT_ALLOWED';
  end if;

  if exists (
    select 1
    from private.gaptrack_service_config as config
    where config.singleton is true
      and config.owner_user_id = target.id
  ) then
    raise exception 'OWNER_ACCOUNT_PROTECTED';
  end if;

  actor_can_delete :=
    actor_is_owner
    or (
      actor.role = 'admin'
      and nullif(pg_catalog.btrim(actor.group_id), '') is not null
      and actor.group_id = target.group_id
    )
    or (
      actor.role = 'admin'
      and nullif(pg_catalog.btrim(target.group_id), '') is null
      and (
        target.created_by_user_id = actor.id
        or pg_catalog.lower(coalesce(target.created_by_email, ''))
           = pg_catalog.lower(coalesce(actor.email, ''))
      )
    );

  if not actor_can_delete then
    raise exception 'NOT_ALLOWED';
  end if;

  if target.role = 'admin'
     and target.active is true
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

  deleted_timestamp := pg_catalog.now();

  update public.gaptrack_profiles
  set
    active = false,
    deleted_at = deleted_timestamp,
    deleted_by_user_id = actor.id,
    updated_at = deleted_timestamp
  where id = target.id;

  return jsonb_build_object(
    'deleted', true,
    'id', target.id,
    'email', target.email,
    'deleted_at', deleted_timestamp
  );
end;
$function$;

reset check_function_bodies;
CREATE TRIGGER gaptrack_guard_assignment_roles BEFORE INSERT OR UPDATE OF state
 ON public.gaptrack_audit_sessions FOR EACH ROW EXECUTE FUNCTION private.gaptrack_guard_assignment_roles();

create policy "Group admins can delete audit sessions" on public.gaptrack_audit_sessions
 as PERMISSIVE for DELETE to authenticated
 using ((((group_id = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id)) AND (( SELECT private.gaptrack_current_role() AS gaptrack_current_role) = 'admin'::text)) OR ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)));

create policy "Group editors can insert audit sessions" on public.gaptrack_audit_sessions
 as PERMISSIVE for INSERT to authenticated
 with check (((owner_user_id = ( SELECT auth.uid() AS uid)) AND (group_id = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id)) AND (( SELECT private.gaptrack_current_role() AS gaptrack_current_role) = ANY (ARRAY['admin'::text, 'auditor'::text, 'contributor'::text]))));

create policy "Group editors can update audit sessions" on public.gaptrack_audit_sessions
 as PERMISSIVE for UPDATE to authenticated
 using ((((group_id = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id)) AND (( SELECT private.gaptrack_current_role() AS gaptrack_current_role) = ANY (ARRAY['admin'::text, 'auditor'::text, 'contributor'::text]))) OR ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)))
 with check ((((group_id = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id)) AND (( SELECT private.gaptrack_current_role() AS gaptrack_current_role) = ANY (ARRAY['admin'::text, 'auditor'::text, 'contributor'::text]))) OR ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)));

create policy "Group members can read audit sessions" on public.gaptrack_audit_sessions
 as PERMISSIVE for SELECT to authenticated
 using (((group_id = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id)) OR (owner_user_id = ( SELECT auth.uid() AS uid)) OR ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)));

create policy "bin_audit_delete" on public.gaptrack_audit_sessions
 as RESTRICTIVE for DELETE to authenticated
 using (false);

create policy "bin_audits" on public.gaptrack_audit_sessions
 as RESTRICTIVE for ALL to authenticated
 using (private.gt_visible(id))
 with check (private.gt_visible(id));

create policy "bin_create" on public.gaptrack_audit_sessions
 as RESTRICTIVE for INSERT to authenticated
 with check ((( SELECT private.gaptrack_current_role() AS gaptrack_current_role) = ANY (ARRAY['admin'::text, 'auditor'::text])));

create policy "gaptrack_audit_sessions_active_gate" on public.gaptrack_audit_sessions
 as RESTRICTIVE for ALL to authenticated
 using (( SELECT private.gaptrack_is_active() AS gaptrack_is_active))
 with check (( SELECT private.gaptrack_is_active() AS gaptrack_is_active));

create policy "gaptrack_block_service_owner_data" on public.gaptrack_audit_sessions
 as RESTRICTIVE for ALL to authenticated
 using ((NOT ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)))
 with check ((NOT ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)));

create policy "gaptrack_session_mfa" on public.gaptrack_audit_sessions
 as RESTRICTIVE for ALL to authenticated
 using (( SELECT private.gaptrack_mfa_satisfied() AS gaptrack_mfa_satisfied))
 with check (( SELECT private.gaptrack_mfa_satisfied() AS gaptrack_mfa_satisfied));

create policy "gaptrack_trial_gate" on public.gaptrack_audit_sessions
 as RESTRICTIVE for ALL to authenticated
 using (( SELECT private.gaptrack_has_plan_access() AS gaptrack_has_plan_access))
 with check (( SELECT private.gaptrack_has_plan_access() AS gaptrack_has_plan_access));

create policy "no_direct_bin" on private.gaptrack_bin
 as PERMISSIVE for ALL to public
 using (false)
 with check (false);

create policy "Team members can read comments" on public.gaptrack_comments
 as PERMISSIVE for SELECT to authenticated
 using (((deleted_at IS NULL) AND ( SELECT private.gaptrack_has_team_access() AS gaptrack_has_team_access) AND (group_id = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id))));

create policy "bin_comments" on public.gaptrack_comments
 as RESTRICTIVE for ALL to authenticated
 using (private.gt_visible(audit_session_id));

create policy "gaptrack_block_service_owner_data" on public.gaptrack_comments
 as RESTRICTIVE for ALL to authenticated
 using ((NOT ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)))
 with check ((NOT ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)));

create policy "gaptrack_session_mfa" on public.gaptrack_comments
 as RESTRICTIVE for ALL to authenticated
 using (( SELECT private.gaptrack_mfa_satisfied() AS gaptrack_mfa_satisfied))
 with check (( SELECT private.gaptrack_mfa_satisfied() AS gaptrack_mfa_satisfied));

create policy "Group editors can delete evidence metadata" on public.gaptrack_evidence_files
 as PERMISSIVE for DELETE to authenticated
 using (((( SELECT private.gaptrack_has_team_access() AS gaptrack_has_team_access) AND (group_id = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id)) AND (( SELECT private.gaptrack_current_role() AS gaptrack_current_role) = ANY (ARRAY['admin'::text, 'auditor'::text, 'contributor'::text]))) OR ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)));

create policy "Group editors can insert evidence metadata" on public.gaptrack_evidence_files
 as PERMISSIVE for INSERT to authenticated
 with check ((( SELECT private.gaptrack_has_team_access() AS gaptrack_has_team_access) AND (owner_user_id = ( SELECT auth.uid() AS uid)) AND (group_id = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id)) AND (( SELECT private.gaptrack_current_role() AS gaptrack_current_role) = ANY (ARRAY['admin'::text, 'auditor'::text, 'contributor'::text]))));

create policy "Group editors can update evidence metadata" on public.gaptrack_evidence_files
 as PERMISSIVE for UPDATE to authenticated
 using (((( SELECT private.gaptrack_has_team_access() AS gaptrack_has_team_access) AND (group_id = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id)) AND (( SELECT private.gaptrack_current_role() AS gaptrack_current_role) = ANY (ARRAY['admin'::text, 'auditor'::text, 'contributor'::text]))) OR ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)))
 with check (((( SELECT private.gaptrack_has_team_access() AS gaptrack_has_team_access) AND (group_id = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id)) AND (( SELECT private.gaptrack_current_role() AS gaptrack_current_role) = ANY (ARRAY['admin'::text, 'auditor'::text, 'contributor'::text]))) OR ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)));

create policy "Group members can read evidence metadata" on public.gaptrack_evidence_files
 as PERMISSIVE for SELECT to authenticated
 using (((( SELECT private.gaptrack_has_team_access() AS gaptrack_has_team_access) AND (group_id = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id))) OR ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)));

create policy "Premium Solo can delete own evidence metadata" on public.gaptrack_evidence_files
 as PERMISSIVE for DELETE to authenticated
 using (((( SELECT private.gaptrack_current_subscription_plan() AS gaptrack_current_subscription_plan) = 'premium_solo'::text) AND (owner_user_id = ( SELECT auth.uid() AS uid))));

create policy "Premium Solo can insert own evidence metadata" on public.gaptrack_evidence_files
 as PERMISSIVE for INSERT to authenticated
 with check (((( SELECT private.gaptrack_current_subscription_plan() AS gaptrack_current_subscription_plan) = 'premium_solo'::text) AND (owner_user_id = ( SELECT auth.uid() AS uid)) AND (group_id IS NULL)));

create policy "Premium Solo can read own evidence metadata" on public.gaptrack_evidence_files
 as PERMISSIVE for SELECT to authenticated
 using (((( SELECT private.gaptrack_current_subscription_plan() AS gaptrack_current_subscription_plan) = 'premium_solo'::text) AND (owner_user_id = ( SELECT auth.uid() AS uid))));

create policy "Premium Solo can update own evidence metadata" on public.gaptrack_evidence_files
 as PERMISSIVE for UPDATE to authenticated
 using (((( SELECT private.gaptrack_current_subscription_plan() AS gaptrack_current_subscription_plan) = 'premium_solo'::text) AND (owner_user_id = ( SELECT auth.uid() AS uid))))
 with check (((( SELECT private.gaptrack_current_subscription_plan() AS gaptrack_current_subscription_plan) = 'premium_solo'::text) AND (owner_user_id = ( SELECT auth.uid() AS uid)) AND (group_id IS NULL)));

create policy "bin_file_delete" on public.gaptrack_evidence_files
 as RESTRICTIVE for DELETE to authenticated
 using (false);

create policy "bin_file_update" on public.gaptrack_evidence_files
 as RESTRICTIVE for UPDATE to authenticated
 using (false)
 with check (false);

create policy "bin_files" on public.gaptrack_evidence_files
 as RESTRICTIVE for ALL to authenticated
 using (private.gt_visible(audit_session_id, control_id, (id)::text))
 with check ((private.gt_visible(audit_session_id, control_id, (id)::text) AND (EXISTS ( SELECT
   FROM gaptrack_audit_sessions a
  WHERE ((a.id = gaptrack_evidence_files.audit_session_id) AND (a.group_id = private.gaptrack_current_group_id())))) AND (storage_bucket = 'gaptrack-evidence'::text) AND (split_part(storage_path, '/'::text, 1) =
CASE
    WHEN (private.gaptrack_current_subscription_plan() = 'premium_solo'::text) THEN (auth.uid())::text
    ELSE private.gaptrack_current_group_id()
END) AND (split_part(storage_path, '/'::text, 2) = audit_session_id) AND (split_part(storage_path, '/'::text, 3) = control_id) AND ("left"(split_part(storage_path, '/'::text, 4), 37) = ((id)::text || '-'::text))));

create policy "gaptrack_block_service_owner_data" on public.gaptrack_evidence_files
 as RESTRICTIVE for ALL to authenticated
 using ((NOT ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)))
 with check ((NOT ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)));

create policy "gaptrack_cloud_plan_gate" on public.gaptrack_evidence_files
 as RESTRICTIVE for ALL to authenticated
 using (( SELECT private.gaptrack_has_cloud_evidence_access() AS gaptrack_has_cloud_evidence_access))
 with check (( SELECT private.gaptrack_has_cloud_evidence_access() AS gaptrack_has_cloud_evidence_access));

create policy "gaptrack_evidence_files_active_gate" on public.gaptrack_evidence_files
 as RESTRICTIVE for ALL to authenticated
 using (( SELECT private.gaptrack_is_active() AS gaptrack_is_active))
 with check (( SELECT private.gaptrack_is_active() AS gaptrack_is_active));

create policy "gaptrack_session_mfa" on public.gaptrack_evidence_files
 as RESTRICTIVE for ALL to authenticated
 using (( SELECT private.gaptrack_mfa_satisfied() AS gaptrack_mfa_satisfied))
 with check (( SELECT private.gaptrack_mfa_satisfied() AS gaptrack_mfa_satisfied));

create policy "gaptrack_profiles_active_gate" on public.gaptrack_profiles
 as RESTRICTIVE for ALL to authenticated
 using (((id = ( SELECT auth.uid() AS uid)) OR ( SELECT private.gaptrack_is_active() AS gaptrack_is_active)))
 with check (( SELECT private.gaptrack_is_active() AS gaptrack_is_active));

create policy "gaptrack_profiles_select_own_or_group_admin" on public.gaptrack_profiles
 as PERMISSIVE for SELECT to authenticated
 using (((id = ( SELECT auth.uid() AS uid)) OR ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner) OR ((( SELECT private.gaptrack_current_role() AS gaptrack_current_role) = 'admin'::text) AND (group_id = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id)))));

create policy "gaptrack_profiles_update_own_or_group_admin" on public.gaptrack_profiles
 as PERMISSIVE for UPDATE to authenticated
 using (((id = ( SELECT auth.uid() AS uid)) OR ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner) OR ((( SELECT private.gaptrack_current_role() AS gaptrack_current_role) = 'admin'::text) AND (group_id = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id)))))
 with check (((id = ( SELECT auth.uid() AS uid)) OR ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner) OR ((( SELECT private.gaptrack_current_role() AS gaptrack_current_role) = 'admin'::text) AND (group_id = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id)))));

create policy "gaptrack_session_mfa" on public.gaptrack_profiles
 as RESTRICTIVE for ALL to authenticated
 using (( SELECT private.gaptrack_mfa_satisfied() AS gaptrack_mfa_satisfied))
 with check (( SELECT private.gaptrack_mfa_satisfied() AS gaptrack_mfa_satisfied));

create policy "GapTrack active user gate" on storage.objects
 as RESTRICTIVE for ALL to authenticated
 using (((bucket_id <> 'gaptrack-evidence'::text) OR ( SELECT private.gaptrack_is_active() AS gaptrack_is_active)))
 with check (((bucket_id <> 'gaptrack-evidence'::text) OR ( SELECT private.gaptrack_is_active() AS gaptrack_is_active)));

create policy "GapTrack cloud plan gate" on storage.objects
 as RESTRICTIVE for ALL to authenticated
 using (((bucket_id <> 'gaptrack-evidence'::text) OR ( SELECT private.gaptrack_has_cloud_evidence_access() AS gaptrack_has_cloud_evidence_access)))
 with check (((bucket_id <> 'gaptrack-evidence'::text) OR ( SELECT private.gaptrack_has_cloud_evidence_access() AS gaptrack_has_cloud_evidence_access)));

create policy "GapTrack group editors can delete evidence objects" on storage.objects
 as PERMISSIVE for DELETE to authenticated
 using (((bucket_id = 'gaptrack-evidence'::text) AND ( SELECT private.gaptrack_has_team_access() AS gaptrack_has_team_access) AND (((storage.foldername(name))[1] = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id)) OR private.gaptrack_user_id_belongs_to_current_group((storage.foldername(name))[1])) AND (( SELECT private.gaptrack_current_role() AS gaptrack_current_role) = ANY (ARRAY['admin'::text, 'auditor'::text, 'contributor'::text]))));

create policy "GapTrack group editors can update evidence objects" on storage.objects
 as PERMISSIVE for UPDATE to authenticated
 using (((bucket_id = 'gaptrack-evidence'::text) AND ( SELECT private.gaptrack_has_team_access() AS gaptrack_has_team_access) AND (((storage.foldername(name))[1] = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id)) OR private.gaptrack_user_id_belongs_to_current_group((storage.foldername(name))[1])) AND (( SELECT private.gaptrack_current_role() AS gaptrack_current_role) = ANY (ARRAY['admin'::text, 'auditor'::text, 'contributor'::text]))))
 with check (((bucket_id = 'gaptrack-evidence'::text) AND ( SELECT private.gaptrack_has_team_access() AS gaptrack_has_team_access) AND ((storage.foldername(name))[1] = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id)) AND (( SELECT private.gaptrack_current_role() AS gaptrack_current_role) = ANY (ARRAY['admin'::text, 'auditor'::text, 'contributor'::text]))));

create policy "GapTrack group editors can upload evidence objects" on storage.objects
 as PERMISSIVE for INSERT to authenticated
 with check (((bucket_id = 'gaptrack-evidence'::text) AND ( SELECT private.gaptrack_has_team_access() AS gaptrack_has_team_access) AND ((storage.foldername(name))[1] = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id)) AND (( SELECT private.gaptrack_current_role() AS gaptrack_current_role) = ANY (ARRAY['admin'::text, 'auditor'::text, 'contributor'::text]))));

create policy "GapTrack group members can read evidence objects" on storage.objects
 as PERMISSIVE for SELECT to authenticated
 using (((bucket_id = 'gaptrack-evidence'::text) AND ((( SELECT private.gaptrack_has_team_access() AS gaptrack_has_team_access) AND (((storage.foldername(name))[1] = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id)) OR private.gaptrack_user_id_belongs_to_current_group((storage.foldername(name))[1]))) OR ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner))));

create policy "Premium Solo can delete own evidence objects" on storage.objects
 as PERMISSIVE for DELETE to authenticated
 using (((bucket_id = 'gaptrack-evidence'::text) AND (( SELECT private.gaptrack_current_subscription_plan() AS gaptrack_current_subscription_plan) = 'premium_solo'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text)));

create policy "Premium Solo can read own evidence objects" on storage.objects
 as PERMISSIVE for SELECT to authenticated
 using (((bucket_id = 'gaptrack-evidence'::text) AND (( SELECT private.gaptrack_current_subscription_plan() AS gaptrack_current_subscription_plan) = 'premium_solo'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text)));

create policy "Premium Solo can update own evidence objects" on storage.objects
 as PERMISSIVE for UPDATE to authenticated
 using (((bucket_id = 'gaptrack-evidence'::text) AND (( SELECT private.gaptrack_current_subscription_plan() AS gaptrack_current_subscription_plan) = 'premium_solo'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text)))
 with check (((bucket_id = 'gaptrack-evidence'::text) AND (( SELECT private.gaptrack_current_subscription_plan() AS gaptrack_current_subscription_plan) = 'premium_solo'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text)));

create policy "Premium Solo can upload own evidence objects" on storage.objects
 as PERMISSIVE for INSERT to authenticated
 with check (((bucket_id = 'gaptrack-evidence'::text) AND (( SELECT private.gaptrack_current_subscription_plan() AS gaptrack_current_subscription_plan) = 'premium_solo'::text) AND ((storage.foldername(name))[1] = (( SELECT auth.uid() AS uid))::text)));

create policy "bin_storage" on storage.objects
 as RESTRICTIVE for ALL to authenticated
 using (((bucket_id <> 'gaptrack-evidence'::text) OR private.gt_file_visible(name)))
 with check (((bucket_id <> 'gaptrack-evidence'::text) OR private.gt_file_visible(name)));

create policy "bin_storage_delete" on storage.objects
 as RESTRICTIVE for DELETE to authenticated
 using ((bucket_id <> 'gaptrack-evidence'::text));

create policy "bin_storage_update" on storage.objects
 as RESTRICTIVE for UPDATE to authenticated
 using ((bucket_id <> 'gaptrack-evidence'::text))
 with check ((bucket_id <> 'gaptrack-evidence'::text));

create policy "gaptrack_block_service_owner_data" on storage.objects
 as RESTRICTIVE for ALL to authenticated
 using (((bucket_id <> ALL (ARRAY['gaptrack-evidence'::text, 'gaptrack-deletion-quarantine'::text])) OR (NOT ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner))))
 with check (((bucket_id <> ALL (ARRAY['gaptrack-evidence'::text, 'gaptrack-deletion-quarantine'::text])) OR (NOT ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner))));

create policy "gaptrack_session_mfa" on storage.objects
 as RESTRICTIVE for ALL to authenticated
 using (((bucket_id <> ALL (ARRAY['gaptrack-evidence'::text, 'gaptrack-deletion-quarantine'::text])) OR ( SELECT private.gaptrack_mfa_satisfied() AS gaptrack_mfa_satisfied)))
 with check (((bucket_id <> ALL (ARRAY['gaptrack-evidence'::text, 'gaptrack-deletion-quarantine'::text])) OR ( SELECT private.gaptrack_mfa_satisfied() AS gaptrack_mfa_satisfied)));

create policy "scan_final_insert" on storage.objects
 as RESTRICTIVE for INSERT to authenticated
 with check (((bucket_id <> 'gaptrack-evidence'::text) OR (NOT ( SELECT private.evidence_scan_enabled() AS evidence_scan_enabled))));

create policy "scan_final_update" on storage.objects
 as RESTRICTIVE for UPDATE to authenticated
 using (((bucket_id <> 'gaptrack-evidence'::text) OR (NOT ( SELECT private.evidence_scan_enabled() AS evidence_scan_enabled))))
 with check (((bucket_id <> 'gaptrack-evidence'::text) OR (NOT ( SELECT private.evidence_scan_enabled() AS evidence_scan_enabled))));

create policy "scan_quarantine_private" on storage.objects
 as RESTRICTIVE for ALL to anon,authenticated
 using ((bucket_id <> 'gaptrack-scan-quarantine'::text))
 with check ((bucket_id <> 'gaptrack-scan-quarantine'::text));

create policy "Team members can read action assignments" on public.gaptrack_action_assignments
 as PERMISSIVE for SELECT to authenticated
 using ((( SELECT private.gaptrack_has_team_access() AS gaptrack_has_team_access) AND (group_id = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id))));

create policy "bin_actions" on public.gaptrack_action_assignments
 as RESTRICTIVE for ALL to authenticated
 using (private.gt_visible(audit_session_id));

create policy "gaptrack_block_service_owner_data" on public.gaptrack_action_assignments
 as RESTRICTIVE for ALL to authenticated
 using ((NOT ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)))
 with check ((NOT ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)));

create policy "gaptrack_session_mfa" on public.gaptrack_action_assignments
 as RESTRICTIVE for ALL to authenticated
 using (( SELECT private.gaptrack_mfa_satisfied() AS gaptrack_mfa_satisfied))
 with check (( SELECT private.gaptrack_mfa_satisfied() AS gaptrack_mfa_satisfied));

create policy "Team members can read evidence reviews" on public.gaptrack_evidence_reviews
 as PERMISSIVE for SELECT to authenticated
 using ((( SELECT private.gaptrack_has_team_access() AS gaptrack_has_team_access) AND (group_id = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id))));

create policy "bin_reviews" on public.gaptrack_evidence_reviews
 as RESTRICTIVE for ALL to authenticated
 using (private.gt_visible(audit_session_id));

create policy "gaptrack_block_service_owner_data" on public.gaptrack_evidence_reviews
 as RESTRICTIVE for ALL to authenticated
 using ((NOT ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)))
 with check ((NOT ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)));

create policy "gaptrack_session_mfa" on public.gaptrack_evidence_reviews
 as RESTRICTIVE for ALL to authenticated
 using (( SELECT private.gaptrack_mfa_satisfied() AS gaptrack_mfa_satisfied))
 with check (( SELECT private.gaptrack_mfa_satisfied() AS gaptrack_mfa_satisfied));

create policy "Users can read own mentions" on public.gaptrack_mentions
 as PERMISSIVE for SELECT to authenticated
 using ((( SELECT private.gaptrack_has_team_access() AS gaptrack_has_team_access) AND (group_id = ( SELECT private.gaptrack_current_group_id() AS gaptrack_current_group_id)) AND (mentioned_user_id = ( SELECT auth.uid() AS uid))));

create policy "bin_mentions" on public.gaptrack_mentions
 as RESTRICTIVE for ALL to authenticated
 using ((EXISTS ( SELECT
   FROM gaptrack_comments c
  WHERE (c.id = gaptrack_mentions.comment_id))));

create policy "gaptrack_block_service_owner_data" on public.gaptrack_mentions
 as RESTRICTIVE for ALL to authenticated
 using ((NOT ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)))
 with check ((NOT ( SELECT private.gaptrack_is_service_owner() AS gaptrack_is_service_owner)));

create policy "gaptrack_session_mfa" on public.gaptrack_mentions
 as RESTRICTIVE for ALL to authenticated
 using (( SELECT private.gaptrack_mfa_satisfied() AS gaptrack_mfa_satisfied))
 with check (( SELECT private.gaptrack_mfa_satisfied() AS gaptrack_mfa_satisfied));
