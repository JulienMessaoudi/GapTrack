-- Run after migration. Disposable fixtures, no customer records and no real files.
begin;
create schema bin_fixture;
create table bin_fixture.gaptrack_audit_sessions(id text primary key,owner_user_id uuid,group_id text,session jsonb,state jsonb,updated_at timestamptz);
create table bin_fixture.gaptrack_evidence_files(id uuid primary key,owner_user_id uuid,group_id text,storage_path text,storage_bucket text,audit_session_id text,control_id text);
create table bin_fixture.gaptrack_bin (like private.gaptrack_bin including all);
create table bin_fixture.gaptrack_proof_guard (like private.gaptrack_proof_guard including all);
create function bin_fixture.gaptrack_current_role() returns text language sql as $$select current_setting('fixture.r')$$;
create function bin_fixture.gaptrack_current_group_id() returns text language sql as $$select current_setting('fixture.grp')$$;
create function bin_fixture.gaptrack_current_subscription_plan() returns text language sql as $$select coalesce(current_setting('fixture.plan',true),'premium_team')$$;
create function bin_fixture.gaptrack_has_team_access() returns boolean language sql as $$select true$$;
create function bin_fixture.gaptrack_is_service_owner() returns boolean language sql as $$select current_setting('fixture.r')='owner'$$;
create function bin_fixture.gaptrack_has_plan_access() returns boolean language sql as $$select true$$;
create function bin_fixture.gaptrack_mfa_satisfied() returns boolean language sql as $$select current_setting('fixture.mfa')='ok'$$;
do $$
declare fn regprocedure;
begin
  foreach fn in array array['private.gt_visible(text,text,text)'::regprocedure,'private.gt_file_visible(text)'::regprocedure,
    'private.gt_track_proofs()'::regprocedure,'private.gt_bin(text,text,text,text,uuid)'::regprocedure,
    'public.gaptrack_bin(text,text,text,text,uuid)'::regprocedure] loop
    execute replace(replace(pg_get_functiondef(fn),'public.','bin_fixture.'),'private.','bin_fixture.');
  end loop;
end $$;
create trigger gt_track_proofs after insert or update on bin_fixture.gaptrack_audit_sessions
for each row execute function bin_fixture.gt_track_proofs();
do $test$
declare
  u uuid:=gen_random_uuid(); v uuid:=gen_random_uuid(); fid uuid:=gen_random_uuid(); ticket uuid; data jsonb;
  path text:='test/a/c/'||fid||'-test.pdf';
begin
  perform set_config('request.jwt.claim.sub',u::text,true);
  perform set_config('fixture.r','admin',true);
  perform set_config('fixture.grp','test',true);
  perform set_config('fixture.mfa','ok',true);
  insert into bin_fixture.gaptrack_audit_sessions values('a',u,'test','{"name":"Test"}','{"evidenceMap":{},"proofStatusMap":{}}',now());
  insert into bin_fixture.gaptrack_evidence_files values(fid,u,'test',path,'gaptrack-evidence','a','c');
  update bin_fixture.gaptrack_audit_sessions set state=jsonb_build_object('evidenceMap',jsonb_build_object('c',
    jsonb_build_array(jsonb_build_object('id',fid,'filename','test.pdf','storageKey',path,'storageKind','backend'),
      '{"id":"n","filename":"note.txt","storageKind":"note","note":"abc"}'::jsonb)),'proofStatusMap','{"c":"added"}'::jsonb);
  perform set_config('fixture.r','contributor',true);
  perform set_config('request.jwt.claim.sub',v::text,true);
  begin
    perform bin_fixture.gaptrack_bin('proof','a','c',fid::text);
    raise exception 'other author';
  exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claim.sub',u::text,true);
  perform bin_fixture.gaptrack_bin('proof','a','c',fid::text);
  if bin_fixture.gt_file_visible(path) then raise exception 'file visible'; end if;
  begin
    perform bin_fixture.gaptrack_bin('audit','a'); raise exception 'non-admin audit';
  exception when insufficient_privilege then null; end;
  perform set_config('fixture.r','admin',true);
  data:=bin_fixture.gaptrack_bin('list');
  if jsonb_array_length(data)<>1 then raise exception 'list'; end if;
  ticket:=(data->0->>'ticket')::uuid;
  perform set_config('fixture.grp','other',true);
  if bin_fixture.gaptrack_bin('list')<>'[]'::jsonb then raise exception 'scope'; end if;
  begin
    perform bin_fixture.gaptrack_bin('restore',ref=>ticket); raise exception 'wrong tenant';
  exception when raise_exception then if sqlerrm<>'BIN_NOT_FOUND' then raise; end if; end;
  perform set_config('fixture.grp','test',true);
  perform bin_fixture.gaptrack_bin('restore',ref=>ticket);
  if not bin_fixture.gt_file_visible(path) then raise exception 'restore'; end if;
  update bin_fixture.gaptrack_audit_sessions set state=jsonb_set(state,'{proofStatusMap,c}','"validated"');
  update bin_fixture.gaptrack_audit_sessions set state=jsonb_set(state,'{proofStatusMap,c}','"added"');
  perform set_config('fixture.r','auditor',true);
  begin
    perform bin_fixture.gaptrack_bin('proof','a','c','n'); raise exception 'validated note';
  exception when insufficient_privilege then null; end;
  perform set_config('fixture.r','admin',true);
  perform bin_fixture.gaptrack_bin('proof','a','c','n');
  if not (bin_fixture.gaptrack_bin('list')->0->>'archived')::boolean then raise exception 'archive'; end if;
  perform bin_fixture.gaptrack_bin('audit','a');
  if bin_fixture.gt_visible('a') or bin_fixture.gt_file_visible(path) then raise exception 'audit visible'; end if;
  update bin_fixture.gaptrack_bin set removed_at=now()-interval '31 days' where item_id='';
  data:=bin_fixture.gaptrack_bin('list');
  if jsonb_array_length(data)<>1 or not (data->0->>'archived')::boolean then raise exception '30d'; end if;
  perform bin_fixture.gaptrack_bin('restore',ref=>(data->0->>'ticket')::uuid);
  if not bin_fixture.gt_visible('a') or not bin_fixture.gt_file_visible(path) then raise exception 'audit restore'; end if;
  perform bin_fixture.gaptrack_bin('restore',ref=>(bin_fixture.gaptrack_bin('list')->0->>'ticket')::uuid);
  if not exists(select from bin_fixture.gaptrack_audit_sessions where state->'evidenceMap'->'c'->0->>'note'='abc') then raise exception 'note restore'; end if;
  begin
    update bin_fixture.gaptrack_audit_sessions set state='{}'; raise exception 'lost evidence';
  exception when raise_exception then if sqlerrm<>'USE_EVIDENCE_BIN' then raise; end if; end;
  perform bin_fixture.gaptrack_bin('audit','a');
  ticket:=(bin_fixture.gaptrack_bin('list')->0->>'ticket')::uuid;
  perform set_config('fixture.plan','free',true);
  insert into bin_fixture.gaptrack_audit_sessions values('blank',u,'test','{"bootstrap":true}','{"rows":[{}]}',now());
  begin
    perform bin_fixture.gaptrack_bin('restore',ref=>ticket); raise exception 'free limit';
  exception when raise_exception then if sqlerrm<>'BIN_FREE_LIMIT' then raise; end if; end;
  update bin_fixture.gaptrack_audit_sessions set state='{}' where id='blank';
  perform bin_fixture.gaptrack_bin('restore',ref=>ticket);
  if bin_fixture.gt_visible('blank') or not bin_fixture.gt_visible('a') then raise exception 'free swap'; end if;
  perform set_config('fixture.r','viewer',true);
  begin
    perform bin_fixture.gaptrack_bin('list'); raise exception 'viewer';
  exception when insufficient_privilege then null; end;
  perform set_config('fixture.r','admin',true);
  perform set_config('fixture.mfa','no',true);
  begin
    perform bin_fixture.gaptrack_bin('list'); raise exception 'mfa';
  exception when insufficient_privilege then null; end;
end $test$;
select true passed;
rollback;
