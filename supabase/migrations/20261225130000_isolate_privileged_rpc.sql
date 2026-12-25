-- Apply as one transaction. Reject other versions of the business functions.
do $preflight$
declare f record;
begin
  for f in select * from (values
    ('public.gaptrack_admin_delete_user_profile(uuid, text)','628fbfa449d3161f22c841dfa85915b0'),
    ('public.gaptrack_create_comment(text, text, text, text, text, uuid[])','b0b62c4d8bda362e33276bd6c8924710'),
    ('public.gaptrack_mark_mention_read(uuid)','434c58a2c0fd0a475cabbe36fce5ba8c'),
    ('public.gaptrack_my_work(integer)','8a91db98f1206b0f2f741ceac4460ae9'),
    ('public.gaptrack_owner_update_user_profile(text, text, text, boolean)','240616e33caa30cdf49714b8c611a418'),
    ('public.gaptrack_team_list_members()','ecd8cdc4a703f2c181335ddf72c9d984')
  ) as versions(signature, fingerprint) loop
    if not exists (select from pg_proc where oid = to_regprocedure(f.signature)
      and prosecdef and md5(prosrc) = f.fingerprint) then
      raise exception 'Unexpected RPC version: %', f.signature;
    end if;
  end loop;
end
$preflight$;

-- No schema lookup by API roles. SQL-standard bodies bind references at creation.
create schema gaptrack_rpc;
revoke all on schema gaptrack_rpc from public, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION gaptrack_rpc.gaptrack_admin_delete_user_profile(target_user_id uuid DEFAULT NULL::uuid, target_email text DEFAULT NULL::text)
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
  if not private.gaptrack_is_active() or
     (not private.gaptrack_is_service_owner() and private.gaptrack_current_role() is distinct from 'admin') then
    raise exception 'NOT_ALLOWED' using errcode = '42501';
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
revoke all on function gaptrack_rpc.gaptrack_admin_delete_user_profile(uuid, text) from public, anon, authenticated, service_role;
grant execute on function gaptrack_rpc.gaptrack_admin_delete_user_profile(uuid, text) to authenticated;

create or replace function public.gaptrack_admin_delete_user_profile(target_user_id uuid DEFAULT NULL::uuid, target_email text DEFAULT NULL::text)
returns jsonb
language sql volatile security invoker
set search_path = ''
begin atomic
  select gaptrack_rpc.gaptrack_admin_delete_user_profile($1, $2);
end;
revoke all on function public.gaptrack_admin_delete_user_profile(uuid, text) from public, anon, authenticated, service_role;
grant execute on function public.gaptrack_admin_delete_user_profile(uuid, text) to authenticated;

CREATE OR REPLACE FUNCTION gaptrack_rpc.gaptrack_create_comment(p_audit_session_id text, p_entity_type text, p_entity_id text, p_control_id text, p_body text, p_mentioned_user_ids uuid[] DEFAULT '{}'::uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_group_id text;
  v_author_name text;
  v_author_email text;
  v_comment public.gaptrack_comments%rowtype;
  v_mentions uuid[] := coalesce(p_mentioned_user_ids, '{}'::uuid[]);
begin
  if not private.gaptrack_mfa_satisfied() then
    raise exception 'MFA_REQUIRED' using errcode = '42501';
  end if;
  if v_user_id is null then
    raise exception using errcode = '42501', message = 'AUTH_REQUIRED';
  end if;

  if not (select private.gaptrack_has_team_access()) then
    raise exception using errcode = '42501', message = 'PREMIUM_TEAM_REQUIRED';
  end if;

  if not coalesce(private.gaptrack_current_role() in ('admin','auditor','contributor'), false) then
    raise exception 'COMMENT_WRITER_ROLE_REQUIRED' using errcode = '42501';
  end if;
  v_group_id := (select private.gaptrack_current_group_id());
  if nullif(btrim(v_group_id), '') is null then
    raise exception using errcode = '42501', message = 'GROUP_REQUIRED';
  end if;

  select profile.name, profile.email
    into v_author_name, v_author_email
  from public.gaptrack_profiles as profile
  where profile.id = v_user_id
    and profile.active is true
    and profile.deleted_at is null
  limit 1;

  if v_author_email is null then
    raise exception using errcode = '42501', message = 'ACTIVE_PROFILE_REQUIRED';
  end if;

  if p_entity_type not in ('control', 'evidence', 'action') then
    raise exception using errcode = '22023', message = 'INVALID_COMMENT_ENTITY';
  end if;

  if nullif(btrim(coalesce(p_audit_session_id, '')), '') is null
     or nullif(btrim(coalesce(p_entity_id, '')), '') is null
  then
    raise exception using errcode = '22023', message = 'INVALID_COMMENT_TARGET';
  end if;

  if char_length(btrim(coalesce(p_body, ''))) < 1
     or char_length(btrim(coalesce(p_body, ''))) > 4000
  then
    raise exception using errcode = '22023', message = 'INVALID_COMMENT_BODY';
  end if;

  if cardinality(v_mentions) > 20 then
    raise exception using errcode = '22023', message = 'TOO_MANY_MENTIONS';
  end if;

  if not exists (
    select 1
    from public.gaptrack_audit_sessions as audit
    where audit.id = p_audit_session_id and private.gt_visible(audit.id)
      and audit.group_id = v_group_id
  ) then
    raise exception using errcode = '42501', message = 'AUDIT_NOT_IN_GROUP';
  end if;

  insert into public.gaptrack_comments (
    group_id,
    audit_session_id,
    entity_type,
    entity_id,
    control_id,
    author_user_id,
    author_name,
    author_email,
    body
  ) values (
    v_group_id,
    p_audit_session_id,
    p_entity_type,
    p_entity_id,
    nullif(btrim(coalesce(p_control_id, '')), ''),
    v_user_id,
    nullif(btrim(coalesce(v_author_name, '')), ''),
    v_author_email,
    btrim(p_body)
  )
  returning * into v_comment;

  insert into public.gaptrack_mentions (comment_id, group_id, mentioned_user_id)
  select distinct v_comment.id, v_group_id, profile.id
  from unnest(v_mentions) as requested(user_id)
  join public.gaptrack_profiles as profile
    on profile.id = requested.user_id
  where profile.active is true
    and profile.deleted_at is null
    and profile.id <> v_user_id
    and coalesce(nullif(profile.group_id, ''), 'group-' || profile.id::text) = v_group_id
  on conflict (comment_id, mentioned_user_id) do nothing;

  return jsonb_build_object(
    'id', v_comment.id,
    'group_id', v_comment.group_id,
    'audit_session_id', v_comment.audit_session_id,
    'entity_type', v_comment.entity_type,
    'entity_id', v_comment.entity_id,
    'control_id', v_comment.control_id,
    'author_user_id', v_comment.author_user_id,
    'author_name', v_comment.author_name,
    'author_email', v_comment.author_email,
    'body', v_comment.body,
    'created_at', v_comment.created_at
  );
end;
$function$;
revoke all on function gaptrack_rpc.gaptrack_create_comment(text, text, text, text, text, uuid[]) from public, anon, authenticated, service_role;
grant execute on function gaptrack_rpc.gaptrack_create_comment(text, text, text, text, text, uuid[]) to authenticated, service_role;

create or replace function public.gaptrack_create_comment(p_audit_session_id text, p_entity_type text, p_entity_id text, p_control_id text, p_body text, p_mentioned_user_ids uuid[] DEFAULT '{}'::uuid[])
returns jsonb
language sql volatile security invoker
set search_path = ''
begin atomic
  select gaptrack_rpc.gaptrack_create_comment($1, $2, $3, $4, $5, $6);
end;
revoke all on function public.gaptrack_create_comment(text, text, text, text, text, uuid[]) from public, anon, authenticated, service_role;
grant execute on function public.gaptrack_create_comment(text, text, text, text, text, uuid[]) to authenticated, service_role;

CREATE OR REPLACE FUNCTION gaptrack_rpc.gaptrack_mark_mention_read(p_mention_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_updated boolean := false;
begin
  if not private.gaptrack_mfa_satisfied() then
    raise exception 'MFA_REQUIRED' using errcode = '42501';
  end if;
  if auth.uid() is null or private.gaptrack_has_team_access() is not true then
    return false;
  end if;

  update public.gaptrack_mentions
  set read_at = coalesce(read_at, now())
  where id = p_mention_id and exists (
    select from public.gaptrack_comments c
    where c.id = gaptrack_mentions.comment_id
      and c.group_id = gaptrack_mentions.group_id and c.deleted_at is null
      and private.gt_visible(c.audit_session_id)
  )
    and mentioned_user_id = auth.uid()
    and group_id = (select private.gaptrack_current_group_id());

  v_updated := found;
  return v_updated;
end;
$function$;
revoke all on function gaptrack_rpc.gaptrack_mark_mention_read(uuid) from public, anon, authenticated, service_role;
grant execute on function gaptrack_rpc.gaptrack_mark_mention_read(uuid) to authenticated, service_role;

create or replace function public.gaptrack_mark_mention_read(p_mention_id uuid)
returns boolean
language sql volatile security invoker
set search_path = ''
begin atomic
  select gaptrack_rpc.gaptrack_mark_mention_read($1);
end;
revoke all on function public.gaptrack_mark_mention_read(uuid) from public, anon, authenticated, service_role;
grant execute on function public.gaptrack_mark_mention_read(uuid) to authenticated, service_role;

CREATE OR REPLACE FUNCTION gaptrack_rpc.gaptrack_my_work(p_limit integer DEFAULT 100)
 RETURNS TABLE(kind text, item_id text, audit_session_id text, control_id text, title text, detail text, due_on date, created_at timestamp with time zone, unread boolean, payload jsonb)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  with ctx as (
    select
      auth.uid() as user_id,
      private.gaptrack_current_group_id() as group_id,
      private.gaptrack_current_role() as role,
      private.gaptrack_has_team_access() as has_team
    where private.gaptrack_mfa_satisfied()
  ), work as (
    select
      'action'::text as kind,
      (assignment.audit_session_id || ':' || assignment.control_id)::text as item_id,
      assignment.audit_session_id,
      assignment.control_id,
      coalesce(nullif(assignment.title, ''), 'Action ' || coalesce(assignment.control_ref, assignment.control_id)) as title,
      coalesce(nullif(assignment.detail, ''), nullif(assignment.owner_label, ''), 'Action assignée') as detail,
      assignment.due_on,
      assignment.updated_at as created_at,
      false as unread,
      jsonb_build_object(
        'priority', assignment.priority,
        'owner_label', assignment.owner_label,
        'control_ref', assignment.control_ref,
        'control_domain', assignment.control_domain,
        'control_status', assignment.control_status
      ) as payload
    from public.gaptrack_action_assignments as assignment
    cross join ctx
    where ctx.has_team
      and assignment.group_id = ctx.group_id
      and assignment.assignee_user_id = ctx.user_id
      and assignment.is_open is true

    union all

    select
      'evidence_review'::text,
      (review.audit_session_id || ':' || review.control_id)::text,
      review.audit_session_id,
      review.control_id,
      ('Preuve à valider — ' || coalesce(review.control_ref, review.control_id))::text,
      coalesce(review.control_domain, 'Validation de preuve')::text,
      null::date,
      coalesce(review.requested_at, review.updated_at) as created_at,
      false as unread,
      jsonb_build_object(
        'status', review.status,
        'control_ref', review.control_ref,
        'control_domain', review.control_domain
      )
    from public.gaptrack_evidence_reviews as review
    cross join ctx
    where ctx.has_team
      and ctx.role in ('admin', 'auditor')
      and review.group_id = ctx.group_id
      and review.status = 'to_validate'

    union all

    select
      'mention'::text,
      mention.id::text,
      comment.audit_session_id,
      comment.control_id,
      ('@' || coalesce(nullif(author.name, ''), author.email, 'Membre'))::text,
      comment.body,
      null::date,
      mention.created_at,
      (mention.read_at is null) as unread,
      jsonb_build_object(
        'comment_id', comment.id,
        'entity_type', comment.entity_type,
        'entity_id', comment.entity_id,
        'author_user_id', comment.author_user_id,
        'author_name', author.name,
        'author_email', author.email
      )
    from public.gaptrack_mentions as mention
    join public.gaptrack_comments as comment
      on comment.id = mention.comment_id
     and comment.deleted_at is null
     and comment.group_id = mention.group_id
    left join public.gaptrack_profiles as author
      on author.id = comment.author_user_id
    cross join ctx
    where ctx.has_team
      and mention.group_id = ctx.group_id
      and mention.mentioned_user_id = ctx.user_id
      and mention.read_at is null
  )
  select work.kind, work.item_id, work.audit_session_id, work.control_id,
         work.title, work.detail, work.due_on, work.created_at, work.unread, work.payload
  from work where private.gt_visible(work.audit_session_id)
  order by
    case work.kind when 'mention' then 0 when 'evidence_review' then 1 else 2 end,
    work.due_on asc nulls last,
    work.created_at desc
  limit greatest(1, least(coalesce(p_limit, 100), 250));
$function$;
revoke all on function gaptrack_rpc.gaptrack_my_work(integer) from public, anon, authenticated, service_role;
grant execute on function gaptrack_rpc.gaptrack_my_work(integer) to authenticated, service_role;

create or replace function public.gaptrack_my_work(p_limit integer DEFAULT 100)
returns TABLE(kind text, item_id text, audit_session_id text, control_id text, title text, detail text, due_on date, created_at timestamp with time zone, unread boolean, payload jsonb)
language sql stable security invoker
set search_path = ''
begin atomic
  select * from gaptrack_rpc.gaptrack_my_work($1);
end;
revoke all on function public.gaptrack_my_work(integer) from public, anon, authenticated, service_role;
grant execute on function public.gaptrack_my_work(integer) to authenticated, service_role;

CREATE OR REPLACE FUNCTION gaptrack_rpc.gaptrack_owner_update_user_profile(target_email text, next_role text DEFAULT NULL::text, next_plan text DEFAULT NULL::text, next_active boolean DEFAULT NULL::boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  normalized_email text;
  target_id uuid;
begin
  if not private.gaptrack_mfa_satisfied() then
    raise exception 'MFA_REQUIRED' using errcode = '42501';
  end if;
  if private.gaptrack_is_service_owner() is not true or private.gaptrack_is_active() is not true then
    raise exception 'NOT_ALLOWED' using errcode = '42501';
  end if;
  normalized_email := pg_catalog.lower(
    pg_catalog.btrim(coalesce(target_email, ''))
  );

  if normalized_email = '' then
    raise exception 'INVALID_TARGET';
  end if;

  select profile.id
    into target_id
  from public.gaptrack_profiles as profile
  where pg_catalog.lower(profile.email) = normalized_email
    and profile.deleted_at is null
  limit 1;

  if target_id is null then
    raise exception 'PROFILE_NOT_FOUND';
  end if;

  return public.gaptrack_service_update_user_profile(
    auth.uid(),
    target_id,
    next_role,
    next_plan,
    next_active
  );
end;
$function$;
revoke all on function gaptrack_rpc.gaptrack_owner_update_user_profile(text, text, text, boolean) from public, anon, authenticated, service_role;
grant execute on function gaptrack_rpc.gaptrack_owner_update_user_profile(text, text, text, boolean) to authenticated;

create or replace function public.gaptrack_owner_update_user_profile(target_email text, next_role text DEFAULT NULL::text, next_plan text DEFAULT NULL::text, next_active boolean DEFAULT NULL::boolean)
returns jsonb
language sql volatile security invoker
set search_path = ''
begin atomic
  select gaptrack_rpc.gaptrack_owner_update_user_profile($1, $2, $3, $4);
end;
revoke all on function public.gaptrack_owner_update_user_profile(text, text, text, boolean) from public, anon, authenticated, service_role;
grant execute on function public.gaptrack_owner_update_user_profile(text, text, text, boolean) to authenticated;

CREATE OR REPLACE FUNCTION gaptrack_rpc.gaptrack_team_list_members()
 RETURNS TABLE(id uuid, email text, name text, role text, group_id text, group_name text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if not private.gaptrack_mfa_satisfied() then
    raise exception 'MFA_REQUIRED' using errcode = '42501';
  end if;
  if auth.uid() is null
     or not (select private.gaptrack_has_team_access())
  then
    return;
  end if;

  return query
  select
    profile.id,
    profile.email,
    profile.name,
    profile.role,
    profile.group_id,
    profile.group_name
  from public.gaptrack_profiles as profile
  where profile.active is true
    and profile.deleted_at is null
    and coalesce(nullif(profile.group_id, ''), 'group-' || profile.id::text)
        = (select private.gaptrack_current_group_id())
  order by coalesce(nullif(profile.name, ''), profile.email), profile.created_at;
end;
$function$;
revoke all on function gaptrack_rpc.gaptrack_team_list_members() from public, anon, authenticated, service_role;
grant execute on function gaptrack_rpc.gaptrack_team_list_members() to authenticated, service_role;

create or replace function public.gaptrack_team_list_members()
returns TABLE(id uuid, email text, name text, role text, group_id text, group_name text)
language sql stable security invoker
set search_path = ''
begin atomic
  select * from gaptrack_rpc.gaptrack_team_list_members();
end;
revoke all on function public.gaptrack_team_list_members() from public, anon, authenticated, service_role;
grant execute on function public.gaptrack_team_list_members() to authenticated, service_role;

notify pgrst, 'reload schema';
