-- Authoritative session decision. Only the caller's own boolean result is exposed.
create function private.gaptrack_mfa_satisfied()
returns boolean language sql stable security definer set search_path = ''
as $$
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
$$;
revoke all on function private.gaptrack_mfa_satisfied() from public, anon;
grant execute on function private.gaptrack_mfa_satisfied() to authenticated;

create function public.gaptrack_session_allowed()
returns boolean language sql stable security invoker set search_path = ''
as $$ select private.gaptrack_mfa_satisfied(); $$;
revoke all on function public.gaptrack_session_allowed() from public, anon;
grant execute on function public.gaptrack_session_allowed() to authenticated;
notify pgrst, 'reload schema';
