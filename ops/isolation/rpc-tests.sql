-- Runs after scenarios.sql in an isolated container. No production writes.
do $$
begin
 perform expect((select count(*)=6 from pg_proc where pronamespace='gaptrack_rpc'::regnamespace
   and prosecdef and proconfig @> array['search_path=""']), 'six restricted implementations');
 perform expect(not has_schema_privilege('authenticated','gaptrack_rpc','USAGE')
   and not has_schema_privilege('anon','gaptrack_rpc','USAGE'), 'no direct schema lookup');
 perform expect((select count(*)=6 from pg_proc p join pg_proc i on p.proname=i.proname
   where p.pronamespace='public'::regnamespace and i.pronamespace='gaptrack_rpc'::regnamespace
   and not p.prosecdef and p.proargtypes=i.proargtypes
   and pg_get_function_arguments(p.oid)=pg_get_function_arguments(i.oid)
   and pg_get_function_result(p.oid)=pg_get_function_result(i.oid)
   and p.provolatile=i.provolatile
   and not has_function_privilege('anon',p.oid,'execute')
   and not has_function_privilege('anon',i.oid,'execute')
   and has_function_privilege('authenticated',p.oid,'execute')), 'API contract and grants');
end $$;
update gaptrack_profiles set email=id::text||'@example.invalid';
set local role authenticated;
call login(5);
do $$ begin
 begin
  perform gaptrack_owner_update_user_profile(person(4)::text||'@example.invalid',next_plan=>'premium_solo');
  raise exception 'missing MFA';
 exception when insufficient_privilege then
  if sqlerrm <> 'MFA_REQUIRED' then raise; end if;
 end;
end $$;
call login(5,'aal2');
do $$ begin
 perform expect((gaptrack_owner_update_user_profile(person(4)::text||'@example.invalid',next_plan=>'premium_solo')->>'subscription_plan')='premium_solo','owner plan change');
 perform expect((gaptrack_owner_update_user_profile(person(4)::text||'@example.invalid',next_plan=>'premium_team')->>'subscription_plan')='premium_team','restore Team');
 perform expect(not exists(select from gaptrack_team_list_members()),'owner team');
 perform expect(not exists(select from gaptrack_my_work()),'owner work');
end $$;
call login(1,'aal2');
do $$ begin
 begin
  perform gaptrack_owner_update_user_profile('missing@example.invalid');
  raise exception 'owner required';
 exception when insufficient_privilege then
  if sqlerrm <> 'NOT_ALLOWED' then raise; end if;
 end;
 perform expect(exists(select from gaptrack_team_list_members() where id=person(4))
   and not exists(select from gaptrack_team_list_members() where group_id<>'A'),'member list');
end $$;
call login(3);
do $$ begin
 begin
  perform gaptrack_create_comment('one','control','c','c','denied');
  raise exception 'viewer cannot comment';
 exception when insufficient_privilege then
  if sqlerrm <> 'COMMENT_WRITER_ROLE_REQUIRED' then raise; end if;
 end;
end $$;
call login(4);
do $$ begin
 perform expect(gaptrack_create_comment('one','control','c','c','fixture',array[person(3)]) ->> 'body'='fixture','comment creation');
end $$;
reset role;
select set_config('fixture.mention',m.id::text,true) from gaptrack_mentions m
 join gaptrack_comments c on c.id=m.comment_id where c.body='fixture';
set local role authenticated;
do $$ begin
 perform expect(not gaptrack_mark_mention_read(current_setting('fixture.mention')::uuid),'other recipient');
end $$;
call login(3);
reset role;
update gaptrack_profiles set subscription_plan='premium_solo' where id=person(3);
set local role authenticated;
do $$ begin
 perform expect(not gaptrack_mark_mention_read(current_setting('fixture.mention')::uuid),'expired team access');
end $$;
reset role;
update gaptrack_profiles set subscription_plan='premium_team' where id=person(3);
set local role authenticated;
do $$ begin
 perform expect(exists(select from gaptrack_my_work() where detail='fixture'),'work visible');
 perform expect(gaptrack_mark_mention_read(current_setting('fixture.mention')::uuid),'recipient read');
 perform expect(not exists(select from gaptrack_my_work(100) where detail='fixture'),'work cleared');
 raise notice 'PASS P1.2 RPC';
end $$;
reset role;
