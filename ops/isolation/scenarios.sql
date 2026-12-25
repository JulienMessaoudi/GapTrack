-- Fixtures use invented identifiers only. No Supabase connection.
create function person(integer) returns uuid language sql immutable as $$
 select lpad($1::text,32,'0')::uuid
$$;
insert into gaptrack_profiles(id,group_id,role,subscription_plan,active)
select person(n),g,r,'premium_team',true from (values
 (1,'A','admin'),(2,'B','admin'),(3,'A','viewer'),(4,'A','contributor'),
 (5,'A','admin'),(6,'A','auditor'),(7,'A','auditor'),(8,'A','auditor')
) as users(n,g,r);
insert into auth.mfa_factors select id,'verified' from gaptrack_profiles where role='admin';
insert into private.gaptrack_service_config values(true,person(5));
insert into gaptrack_audit_sessions(id,group_id,owner_user_id,state)
values ('one','A',person(1),'{}'), ('two','B',person(2),'{}');
insert into gaptrack_evidence_files(id,group_id,audit_session_id,control_id,owner_user_id,storage_path)
select person(100+row_number() over(order by id)::int),group_id,id,'c',case when group_id='A' then person(7) else owner_user_id end,
 group_id||'/'||id||'/c/proof' from gaptrack_audit_sessions;
insert into storage.objects select 'gaptrack-evidence',storage_path from gaptrack_evidence_files;
insert into gaptrack_comments(id,group_id,audit_session_id) select gen_random_uuid(),group_id,id from gaptrack_audit_sessions;
insert into gaptrack_action_assignments(group_id,audit_session_id) select group_id,id from gaptrack_audit_sessions;
insert into gaptrack_evidence_reviews(group_id,audit_session_id) select group_id,id from gaptrack_audit_sessions;
insert into gaptrack_mentions(group_id,mentioned_user_id,comment_id)
select c.group_id,p.id,c.id from gaptrack_profiles p cross join gaptrack_comments c;

create procedure login(n int,level text default 'aal1') language plpgsql as $$
begin
 perform set_config('fixture.uid',person(n)::text,true);
 perform set_config('fixture.aal',level,true);
end $$;

create function expect(ok boolean,label text) returns void language plpgsql as $$
begin
 if ok is not true then raise exception 'FAILED %',label; end if;
end $$;

-- Positive and negative checks together. NULL means no business rows at all.
create procedure visible(label text,g text) language plpgsql as $$
declare t text; ok boolean; expected int := case when g is null then 0 else 1 end;
begin
 perform expect(current_user='authenticated' and row_security_active('gaptrack_audit_sessions'), 'RLS context');
 foreach t in array array['gaptrack_audit_sessions','gaptrack_evidence_files','gaptrack_comments',
   'gaptrack_action_assignments','gaptrack_evidence_reviews','gaptrack_mentions'] loop
   execute format('select count(*)=$1 and count(*) filter(where group_id=$2)=$1 from %I',t)
     into ok using expected,g;
   perform expect(ok,label||' / '||t);
 end loop;
 perform expect((select count(*)=expected and count(*) filter(where split_part(name,'/',1)=g)=expected
   from storage.objects),label||' / objects');
 raise notice 'PASS %',label;
end $$;

create procedure changed(label text,stmt text,wanted int) language plpgsql as $$
declare actual int;
begin
 begin
   execute stmt;
   get diagnostics actual = row_count;
 exception when insufficient_privilege then
   actual := 0;
 end;
 perform expect(actual=wanted,label);
 raise notice 'PASS %',label;
end $$;

set local role authenticated;
call login(1);
call visible('admin without MFA',null);
call login(1,'aal2');
call visible('admin A','A');
call changed('edit own audit',$q$update gaptrack_audit_sessions set state='{"n":1}' where id='one'$q$,1);
call changed('other company read-only boundary',$q$update gaptrack_audit_sessions set state='{}' where id='two'$q$,0);
call changed('foreign assignment',format('update gaptrack_audit_sessions set state=%L where id=''one''',
 jsonb_build_object('plans',jsonb_build_object('c',jsonb_build_object('assigneeUserId',person(2))))),0);
call changed('preserve evidence metadata','delete from gaptrack_evidence_files',0);
call changed('preserve evidence objects','delete from storage.objects',0);
do $$ begin
 perform expect(not exists(select from gaptrack_profiles where group_id='B'),'admin profiles');
 begin
   perform gaptrack_admin_delete_user_profile(person(2));
   raise exception 'unexpected deletion';
 exception when raise_exception then
   if sqlerrm <> 'NOT_ALLOWED' then raise; end if;
 end;
end $$;
call login(2,'aal2');
call visible('admin B','B');
call login(3);
call visible('viewer A','A');
call changed('viewer cannot edit','update gaptrack_audit_sessions set state=null',0);
call changed('viewer cannot upload',$q$insert into storage.objects values ('gaptrack-evidence','A/one/c/new')$q$,0);
call login(4);
call visible('contributor A','A');
savepoint uploads;
call changed('contributor can upload for A',$q$insert into storage.objects values ('gaptrack-evidence','A/one/c/new')$q$,1);
call changed('contributor cannot upload for B',$q$insert into storage.objects values ('gaptrack-evidence','B/two/c/new')$q$,0);
rollback to uploads;
call changed('contributor edit A',$q$update gaptrack_audit_sessions set state='{}' where id='one'$q$,1);
call changed('contributor cannot create audit',$q$insert into gaptrack_audit_sessions(id,group_id,owner_user_id)
 values ('new','A',auth.uid())$q$,0);
call changed('contributor cannot delete','delete from gaptrack_audit_sessions',0);
call login(5,'aal2');
call visible('service owner with MFA',null);
call changed('owner cannot edit','update gaptrack_audit_sessions set state=null',0);
call login(6);
call visible('active member','A');
reset role;
update gaptrack_profiles set active=false where id=person(6);
set local role authenticated;
call visible('suspended with existing session',null);
reset role;
update gaptrack_profiles set active=true,group_id='B' where id=person(6);
set local role authenticated;
call visible('member transferred to B','B');
call changed('no edits after departure',$q$update gaptrack_audit_sessions set state='{}' where id='one'$q$,0);
call login(1,'aal2');
do $$ begin
 perform expect((gaptrack_admin_delete_user_profile(person(7))->>'deleted')::bool,'soft deletion');
end $$;
call login(7);
call visible('deleted profile',null);
call login(1,'aal2');
call visible('preserved company records','A');
do $$ begin
 perform expect(exists(select from gaptrack_evidence_files where owner_user_id=person(7)), 'former author proof');
end $$;
reset role;
insert into private.gaptrack_bin(audit_id,item_id) values ('one','');
set local role authenticated;
call visible('recycled audit and dependencies',null);
reset role;
update private.gaptrack_bin set restored_at=now();
set local role authenticated;
call visible('restored audit and dependencies','A');
reset role;
update gaptrack_profiles set subscription_plan='premium_solo',group_id=null where id=person(8);
insert into gaptrack_audit_sessions values('personal',person(8),'{}','{}',now(),now(),'group-'||person(8));
set local role authenticated;
call login(8);
do $$ begin
 perform expect((select array_agg(id)=array['personal'] from gaptrack_audit_sessions),'personal audit');
 perform expect(not exists(select from gaptrack_comments),'Solo without collaboration');
end $$;
reset role;
update gaptrack_profiles set subscription_plan='premium_team',group_id='A' where id=person(8);
set local role authenticated;
do $$ begin
 perform expect((select array_agg(id order by id)=array['one','personal'] from gaptrack_audit_sessions),'Solo to Team');
 perform expect((select array_agg(group_id)=array['A'] from gaptrack_comments),'Team collaboration');
end $$;
reset role;
update gaptrack_profiles set subscription_plan='free',free_expires_at=now()+interval '1 hour' where id=person(8);
set local role authenticated;
do $$ begin
 perform expect(exists(select from gaptrack_audit_sessions where id='personal'),'trial active');
 perform expect(not exists(select from storage.objects),'trial without cloud');
end $$;
reset role;
update gaptrack_profiles set free_expires_at=now()-interval '1 hour' where id=person(8);
set local role authenticated;
call visible('expired trial',null);
call changed('expired write','update gaptrack_audit_sessions set state=null',0);
reset role;
