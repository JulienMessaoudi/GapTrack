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

CREATE OR REPLACE FUNCTION private.gaptrack_validate_collaboration_state()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid := auth.uid();
  v_group_id text;
  v_role text;
  v_has_team boolean;
  v_control_id text;
  v_plan jsonb;
  v_assignee_text text;
  v_assignee uuid;
  v_status text;
  v_old_status text;
begin
  -- Server-side maintenance jobs are allowed to bypass client authorization checks.
  if v_actor is null then
    return new;
  end if;

  v_group_id := (select private.gaptrack_current_group_id());
  v_role := (select private.gaptrack_current_role());
  v_has_team := coalesce(private.gaptrack_has_team_access(), false);

  -- A Solo snapshot must not silently drop or replace a stored assignment.
  if tg_op = 'UPDATE' and not v_has_team and exists (
    select 1 from jsonb_each(coalesce(old.state->'plans', '{}'::jsonb)) as prev
    where nullif(btrim(prev.value->>'assigneeUserId'), '') is not null
      and (prev.value->>'assigneeUserId') is distinct from
          (new.state->'plans'->prev.key->>'assigneeUserId')
  ) then
    raise exception using errcode = '42501', message = 'PREMIUM_TEAM_REQUIRED_FOR_ASSIGNMENTS';
  end if;

  for v_control_id, v_plan in
    select key, value
    from jsonb_each(coalesce(new.state->'plans', '{}'::jsonb))
  loop
    v_assignee_text := nullif(btrim(coalesce(v_plan->>'assigneeUserId', '')), '');
    if tg_op = 'UPDATE' and new.id = old.id
       and new.owner_user_id is not distinct from old.owner_user_id
       and new.group_id is not distinct from old.group_id
       and old.state->'plans'->v_control_id->>'assigneeUserId' = v_plan->>'assigneeUserId' then
      continue;
    end if;
    if v_assignee_text is not null then
      if not v_has_team then
        raise exception using errcode = '42501', message = 'PREMIUM_TEAM_REQUIRED_FOR_ASSIGNMENTS';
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
          and coalesce(nullif(profile.group_id, ''), 'group-' || profile.id::text) = v_group_id
      ) then
        raise exception using errcode = '42501', message = 'ASSIGNEE_NOT_IN_GROUP';
      end if;
    end if;
  end loop;

  for v_control_id, v_status in
    select key, value
    from jsonb_each_text(coalesce(new.state->'proofStatusMap', '{}'::jsonb))
    where value in ('to_validate', 'validated', 'refused')
  loop
    -- Only a transition into a Team review state requires Team access.
    if tg_op = 'UPDATE' and new.id = old.id
       and new.owner_user_id is not distinct from old.owner_user_id
       and new.group_id is not distinct from old.group_id
       and old.state->'proofStatusMap'->>v_control_id = v_status then
      continue;
    end if;
    if not v_has_team then
      raise exception using errcode = '42501', message = 'PREMIUM_TEAM_REQUIRED_FOR_EVIDENCE_REVIEW';
    end if;

    v_old_status := case
      when tg_op = 'UPDATE' then old.state->'proofStatusMap'->>v_control_id
      else null
    end;

    if v_status in ('validated', 'refused')
       and v_status is distinct from v_old_status
       and coalesce(v_role, '') not in ('admin', 'auditor')
    then
      raise exception using errcode = '42501', message = 'EVIDENCE_REVIEWER_ROLE_REQUIRED';
    end if;
  end loop;

  return new;
end;
$function$;
