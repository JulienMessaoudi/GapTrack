begin;
-- Run in a transaction on a seeded database. No accounts or factors are changed.
do $test$
declare actor uuid; tested int := 0;
begin
  for actor in select id from public.gaptrack_profiles where active and deleted_at is null and role = 'admin' loop
    tested := tested + 1;
    perform set_config('request.jwt.claim.sub', actor::text, true);
    perform set_config('request.jwt.claims',json_build_object('sub',actor,'role','authenticated','aal','aal1')::text,true);
    set local role authenticated;
    if public.gaptrack_session_allowed() then raise exception 'AAL1 admin accepted'; end if;
    if exists(select from public.gaptrack_profiles) or exists(select from public.gaptrack_audit_sessions)
       or exists(select from public.gaptrack_evidence_files) or exists(select from storage.objects where bucket_id='gaptrack-evidence')
       or exists(select from public.gaptrack_my_work(1)) then raise exception 'AAL1 visible data'; end if;
    begin
      perform public.gaptrack_team_list_members();
      raise exception 'AAL1 team RPC accepted';
    exception when insufficient_privilege then
      if sqlerrm <> 'MFA_REQUIRED' then raise; end if;
    end;
    reset role;
  end loop;
  if tested=0 then raise exception 'Seed an admin profile first'; end if;
end $test$;
rollback;
