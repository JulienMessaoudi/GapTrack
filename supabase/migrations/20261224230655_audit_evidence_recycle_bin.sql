create table private.gaptrack_bin (
 ticket uuid primary key default gen_random_uuid(),
 audit_id text not null references public.gaptrack_audit_sessions(id) on delete cascade,
 control_id text not null default '', item_id text not null default '', item jsonb,
 was_validated boolean not null default false, removed_by uuid not null,
 removed_at timestamptz not null default now(), restored_at timestamptz, restored_by uuid
);
create unique index gaptrack_bin_open on private.gaptrack_bin(audit_id,control_id,item_id) where restored_at is null;
create table private.gaptrack_proof_guard (
 audit_id text not null references public.gaptrack_audit_sessions(id) on delete cascade,
 control_id text not null, item_id text not null, author uuid, validated boolean not null default false,
 primary key(audit_id,control_id,item_id)
);
alter table private.gaptrack_bin enable row level security;
alter table private.gaptrack_proof_guard enable row level security;
create policy no_direct_bin on private.gaptrack_bin for all using(false) with check(false);
create policy no_direct_guard on private.gaptrack_proof_guard for all using(false) with check(false);
revoke all on private.gaptrack_bin, private.gaptrack_proof_guard from public,anon,authenticated;

create function private.gt_visible(a text,c text default '',i text default '') returns boolean
language sql stable security definer set search_path='' as $$
 select not exists(select 1 from private.gaptrack_bin b where b.audit_id=a and b.restored_at is null
   and (b.item_id='' or (b.control_id=c and b.item_id=i)));
$$;
create function private.gt_file_visible(path text) returns boolean
language sql stable security definer set search_path='' as $$
 select private.gt_visible(split_part(path,'/',2),split_part(path,'/',3),left(split_part(path,'/',4),36))
 and not exists(select from public.gaptrack_evidence_files e where e.storage_path=path
   and not private.gt_visible(e.audit_session_id,e.control_id,e.id::text));
$$;
revoke all on function private.gt_visible(text,text,text),private.gt_file_visible(text) from public,anon;
grant execute on function private.gt_visible(text,text,text),private.gt_file_visible(text) to authenticated;
create policy bin_audits on public.gaptrack_audit_sessions as restrictive for all to authenticated
 using (private.gt_visible(id)) with check (private.gt_visible(id));
create policy bin_create on public.gaptrack_audit_sessions as restrictive for insert to authenticated
 with check ((select private.gaptrack_current_role()) in ('admin','auditor'));
create policy bin_files on public.gaptrack_evidence_files as restrictive for all to authenticated
 using (private.gt_visible(audit_session_id,control_id,id::text))
 with check (private.gt_visible(audit_session_id,control_id,id::text)
   and exists(select from public.gaptrack_audit_sessions a where a.id=audit_session_id and a.group_id=private.gaptrack_current_group_id())
   and storage_bucket='gaptrack-evidence' and split_part(storage_path,'/',1)=
    case when private.gaptrack_current_subscription_plan()='premium_solo' then auth.uid()::text else private.gaptrack_current_group_id() end
   and split_part(storage_path,'/',2)=audit_session_id and split_part(storage_path,'/',3)=control_id
   and left(split_part(storage_path,'/',4),37)=id::text||'-');
create policy bin_storage on storage.objects as restrictive for all to authenticated
 using (bucket_id<>'gaptrack-evidence' or private.gt_file_visible(name))
 with check (bucket_id<>'gaptrack-evidence' or private.gt_file_visible(name));
create policy bin_storage_delete on storage.objects as restrictive for delete to authenticated
 using (bucket_id<>'gaptrack-evidence');
create policy bin_storage_update on storage.objects as restrictive for update to authenticated
 using (bucket_id<>'gaptrack-evidence') with check (bucket_id<>'gaptrack-evidence');
create policy bin_audit_delete on public.gaptrack_audit_sessions as restrictive for delete to authenticated using(false);
create policy bin_file_delete on public.gaptrack_evidence_files as restrictive for delete to authenticated using(false);
create policy bin_file_update on public.gaptrack_evidence_files as restrictive for update to authenticated using(false) with check(false);
create policy bin_comments on public.gaptrack_comments as restrictive for all to authenticated using(private.gt_visible(audit_session_id));
create policy bin_actions on public.gaptrack_action_assignments as restrictive for all to authenticated using(private.gt_visible(audit_session_id));
create policy bin_reviews on public.gaptrack_evidence_reviews as restrictive for all to authenticated using(private.gt_visible(audit_session_id));
create policy bin_mentions on public.gaptrack_mentions as restrictive for all to authenticated
 using(exists(select from public.gaptrack_comments c where c.id=comment_id));

-- Track original authors and validation independently of editable JSON.
create function private.gt_track_proofs() returns trigger language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid(); x record; prior jsonb; entry jsonb; author_id uuid; locked boolean;
begin
  if actor is null then return new; end if;
  if tg_op='UPDATE' then
    if old.id<>new.id or old.group_id is distinct from new.group_id or old.owner_user_id<>new.owner_user_id then
      raise exception 'AUDIT_IDENTITY_LOCKED'; end if;
    if new.state->'evidenceMap' is not distinct from old.state->'evidenceMap'
       and new.state->'proofStatusMap' is not distinct from old.state->'proofStatusMap' then return new; end if;
    prior:=old.state;
  end if;
  for x in select m.key c, f.value obj, f.value->>'id' i from jsonb_each(coalesce(prior->'evidenceMap','{}')) m
    cross join lateral jsonb_array_elements(m.value) f loop
    select value into entry from jsonb_array_elements(new.state->'evidenceMap'->x.c)
       where value->>'id'=x.i;
    if entry is null then
      if not exists(select from private.gaptrack_bin b where b.audit_id=new.id and b.control_id=x.c
        and b.item_id=x.i and b.restored_at is null) then raise exception 'USE_EVIDENCE_BIN'; end if;
    elsif entry->'note' is distinct from x.obj->'note' or entry->>'storageKey' is distinct from x.obj->>'storageKey'
      or entry->>'storageKind' is distinct from x.obj->>'storageKind' then raise exception 'EVIDENCE_CONTENT_LOCKED';
    end if;
  end loop;
  for x in select m.key c, f.value obj, f.value->>'id' i from jsonb_each(coalesce(new.state->'evidenceMap','{}')) m
    cross join lateral jsonb_array_elements(m.value) f loop
    if coalesce(x.i,'')='' or x.c='' or exists(select from private.gaptrack_bin b where b.audit_id=new.id
      and b.control_id=x.c and b.item_id=x.i and b.restored_at is null) then raise exception 'EVIDENCE_IN_BIN'; end if;
    select value into entry from jsonb_array_elements(prior->'evidenceMap'->x.c) where value->>'id'=x.i;
    locked:=coalesce(new.state->'proofStatusMap'->>x.c='validated',false)
      or coalesce(prior->'proofStatusMap'->>x.c='validated' and entry is not null,false)
      or coalesce(entry->>'reviewStatus'='validated',false);
    if x.obj->>'storageKind'='backend' then
      select e.owner_user_id into author_id from public.gaptrack_evidence_files e where e.id::text=x.i
        and e.audit_session_id=new.id and e.control_id=x.c and e.storage_path=x.obj->>'storageKey';
      if author_id is null and entry is null then raise exception 'EVIDENCE_MISMATCH'; end if;
    else
      author_id:=case when entry is null then actor end;
    end if;
    insert into private.gaptrack_proof_guard as g(audit_id,control_id,item_id,author,validated)
     values(new.id,x.c,x.i,author_id,locked)
     on conflict(audit_id,control_id,item_id) do update set validated=true where excluded.validated and not g.validated;
  end loop;
  return new;
end $$;
revoke all on function private.gt_track_proofs() from public,anon,authenticated;
create trigger gt_track_proofs after insert or update on public.gaptrack_audit_sessions
for each row execute function private.gt_track_proofs();

create function private.gt_bin(op text, audit text, control text, item text, ref uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  actor uuid:=auth.uid(); r text:=private.gaptrack_current_role(); grp text:=private.gaptrack_current_group_id();
  a public.gaptrack_audit_sessions%rowtype; b private.gaptrack_bin%rowtype;
  entry jsonb; items jsonb; st jsonb; author_id uuid; locked boolean; result jsonb;
begin
  if actor is null or grp is null or coalesce(r,'') not in ('admin','auditor','contributor')
    or private.gaptrack_is_service_owner() or not private.gaptrack_mfa_satisfied()
    or not private.gaptrack_has_plan_access() then raise exception 'BIN_FORBIDDEN' using errcode='42501'; end if;
  if op in ('list','audit','restore') and r<>'admin' then raise exception 'BIN_FORBIDDEN' using errcode='42501'; end if;
  if op='list' and r='admin' then
    select coalesce(jsonb_agg(jsonb_build_object('ticket',t.ticket,'audit',s.session->>'name',
        'file',t.item->>'filename','control',t.control_id,'removed',t.removed_at,'validated',t.was_validated,
        'archived',t.was_validated or t.removed_at<=now()-interval '30 days',
        'local',t.item->>'storageKind'='indexeddb') order by t.removed_at desc),'[]') into result
    from private.gaptrack_bin t join public.gaptrack_audit_sessions s on s.id=t.audit_id
    where s.group_id=grp and t.restored_at is null and (t.item_id='' or private.gt_visible(t.audit_id))
      and (t.item->>'storageKind' is distinct from 'backend' or exists(
        select from public.gaptrack_evidence_files e where e.id::text=t.item_id and e.audit_session_id=t.audit_id
        and ((e.group_id=grp and private.gaptrack_has_team_access()) or
             (e.group_id is null and e.owner_user_id=actor and private.gaptrack_current_subscription_plan()='premium_solo'))));
    return result;
  end if;
  if op='restore' and r='admin' then
    select t.* into b from private.gaptrack_bin t join public.gaptrack_audit_sessions s on s.id=t.audit_id
      where t.ticket=ref and s.group_id=grp and t.restored_at is null for update of t;
    if not found then raise exception 'BIN_NOT_FOUND'; end if;
    audit:=b.audit_id; control:=b.control_id; item:=b.item_id;
  end if;
  select s.* into a from public.gaptrack_audit_sessions s where s.id=audit and s.group_id=grp for update;
  if not found then raise exception 'BIN_NOT_FOUND'; end if;
  if op='restore' and r='admin' and b.ticket is not null and b.item_id='' then
    if private.gaptrack_current_subscription_plan()='free' then
      perform pg_advisory_xact_lock(hashtextextended('bin-restore:'||grp,0));
      for entry in select to_jsonb(s) from public.gaptrack_audit_sessions s where s.group_id=grp
        and private.gt_visible(s.id) and s.id<>a.id for update loop
        if entry->'session'->>'bootstrap' is distinct from 'true'
           or coalesce(entry->'state'->'rows','[]')<>'[]'::jsonb
           or coalesce(entry->'state'->'evidenceMap','{}')<>'{}'::jsonb
           or coalesce(entry->'state'->'plans','{}')<>'{}'::jsonb
           or coalesce(entry->'state'->'auditLog','[]')<>'[]'::jsonb then raise exception 'BIN_FREE_LIMIT'; end if;
        insert into private.gaptrack_bin(audit_id,removed_by) values(entry->>'id',actor);
      end loop;
    end if;
    update private.gaptrack_bin set restored_at=now(), restored_by=actor where ticket=b.ticket;
    return 'true';
  end if;
  if not private.gt_visible(a.id) then raise exception 'BIN_PARENT_HIDDEN'; end if;
  if op='audit' and r='admin' then
    insert into private.gaptrack_bin(audit_id,removed_by) values(a.id,actor);
    return 'true';
  end if;
  if nullif(control,'') is null or nullif(item,'') is null then raise exception 'BIN_INVALID_ITEM'; end if;
  st:=a.state;
  items:=coalesce(st->'evidenceMap'->control,'[]');
  select value into entry from jsonb_array_elements(items) where value->>'id'=item;
  if op='restore' and r='admin' and b.ticket is not null then
    if entry is not null then raise exception 'BIN_CONFLICT'; end if;
    if b.item->>'storageKind'='backend' and not exists(
      select from public.gaptrack_evidence_files e where e.id::text=item and e.audit_session_id=a.id and e.control_id=control
      and ((e.group_id=grp and private.gaptrack_has_team_access()) or
           (e.group_id is null and e.owner_user_id=actor and private.gaptrack_current_subscription_plan()='premium_solo'))
    ) then raise exception 'BIN_FILE_UNAVAILABLE'; end if;
    update private.gaptrack_bin set restored_at=now(), restored_by=actor where ticket=b.ticket;
    items:=jsonb_build_array(b.item)||items;
  elsif op='proof' and entry is not null then
    select g.author,g.validated into author_id,locked from private.gaptrack_proof_guard g
      where g.audit_id=a.id and g.control_id=control and g.item_id=item;
    if entry->>'storageKind'='backend' then
      select e.owner_user_id into author_id from public.gaptrack_evidence_files e
        where e.id::text=item and e.audit_session_id=a.id and e.control_id=control and e.storage_path=entry->>'storageKey'
        and ((e.group_id=grp and private.gaptrack_has_team_access()) or
             (e.group_id is null and e.owner_user_id=actor and private.gaptrack_current_subscription_plan()='premium_solo'));
      if not found then raise exception 'BIN_FILE_UNAVAILABLE'; end if;
    end if;
    locked:=coalesce(locked,false) or coalesce(st->'proofStatusMap'->>control='validated',false)
      or coalesce(entry->>'reviewStatus'='validated',false);
    if r<>'admin' and (locked or author_id is distinct from actor) then raise exception 'BIN_FORBIDDEN' using errcode='42501'; end if;
    insert into private.gaptrack_bin(audit_id,control_id,item_id,item,was_validated,removed_by)
      values(a.id,control,item,entry,locked,actor);
    insert into private.gaptrack_proof_guard as g(audit_id,control_id,item_id,author,validated)
      values(a.id,control,item,author_id,locked) on conflict(audit_id,control_id,item_id) do update set validated=g.validated or excluded.validated;
    select coalesce(jsonb_agg(value order by n),'[]') into items from jsonb_array_elements(items) with ordinality f(value,n)
      where value->>'id' is distinct from item;
  else raise exception 'BIN_FORBIDDEN' using errcode='42501';
  end if;
  st:=jsonb_set(st,'{evidenceMap}',coalesce(st->'evidenceMap','{}')||jsonb_build_object(control,items));
  st:=jsonb_set(st,'{proofStatusMap}',coalesce(st->'proofStatusMap','{}')||jsonb_build_object(control,
    case when jsonb_array_length(items)=0 then 'absent'
      when op='restore' then 'added' else coalesce(st->'proofStatusMap'->>control,'added') end));
  update public.gaptrack_audit_sessions set state=st,updated_at=now() where id=a.id;
  return 'true';
end $$;
create function public.gaptrack_bin(op text, audit text default null, control text default null, item text default null, ref uuid default null)
returns jsonb language sql security invoker set search_path='' as $$
 select private.gt_bin(op,audit,control,item,ref);
$$;
revoke all on function private.gt_bin(text,text,text,text,uuid),public.gaptrack_bin(text,text,text,text,uuid) from public,anon;
grant execute on function private.gt_bin(text,text,text,text,uuid),public.gaptrack_bin(text,text,text,text,uuid) to authenticated;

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
  where id = p_mention_id and exists(select from public.gaptrack_comments c where c.id=comment_id and private.gt_visible(c.audit_session_id))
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
  from work where private.gt_visible(work.audit_session_id)
  order by
    case work.kind when 'mention' then 0 when 'evidence_review' then 1 else 2 end,
    work.due_on asc nulls last,
    work.created_at desc
  limit greatest(1, least(coalesce(p_limit, 100), 250));
$function$;
notify pgrst, 'reload schema';
