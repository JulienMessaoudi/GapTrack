-- Only before first use. Never discard trash or attribution history.
begin;
do $$ begin
  if exists(select from private.gaptrack_bin) or exists(select from private.gaptrack_proof_guard) then
    raise exception 'Preserve bin contents and authors before rollback';
  end if;
end $$;
CREATE OR REPLACE FUNCTION public.gaptrack_create_comment(p_audit_session_id text, p_entity_type text, p_entity_id text, p_control_id text, p_body text, p_mentioned_user_ids uuid[] DEFAULT '{}'::uuid[])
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
    where audit.id = p_audit_session_id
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
CREATE OR REPLACE FUNCTION public.gaptrack_mark_mention_read(p_mention_id uuid)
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
CREATE OR REPLACE FUNCTION public.gaptrack_my_work(p_limit integer DEFAULT 100)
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
  from work
  order by
    case work.kind when 'mention' then 0 when 'evidence_review' then 1 else 2 end,
    work.due_on asc nulls last,
    work.created_at desc
  limit greatest(1, least(coalesce(p_limit, 100), 250));
$function$;
drop policy bin_audits on public.gaptrack_audit_sessions;
drop policy bin_create on public.gaptrack_audit_sessions;
drop policy bin_files on public.gaptrack_evidence_files;
drop policy bin_storage on storage.objects;
drop policy bin_storage_delete on storage.objects;
drop policy bin_storage_update on storage.objects;
drop policy bin_audit_delete on public.gaptrack_audit_sessions;
drop policy bin_file_delete on public.gaptrack_evidence_files;
drop policy bin_file_update on public.gaptrack_evidence_files;
drop policy bin_comments on public.gaptrack_comments;
drop policy bin_actions on public.gaptrack_action_assignments;
drop policy bin_reviews on public.gaptrack_evidence_reviews;
drop policy bin_mentions on public.gaptrack_mentions;
drop trigger gt_track_proofs on public.gaptrack_audit_sessions;
drop function private.gt_track_proofs();
drop function public.gaptrack_bin(text,text,text,text,uuid);
drop function private.gt_bin(text,text,text,text,uuid);
drop function private.gt_file_visible(text);
drop function private.gt_visible(text,text,text);
drop table private.gaptrack_proof_guard;
drop table private.gaptrack_bin;
notify pgrst,'reload schema';
commit;
