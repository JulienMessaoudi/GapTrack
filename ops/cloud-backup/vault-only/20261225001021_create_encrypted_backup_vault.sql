-- Only for the dedicated backup project, never the main application.
do $$ begin
  if exists (select from storage.buckets) or to_regclass('public.gaptrack_profiles') is not null then
    raise exception 'Expected a new empty backup project';
  end if;
end $$;

create schema if not exists private;
create table private.backup_writer (
  singleton boolean primary key default true check(singleton),
  user_id uuid unique not null references auth.users(id) on delete cascade
);
alter table private.backup_writer enable row level security;
create policy no_direct_access on private.backup_writer for all using(false) with check(false);
revoke all on private.backup_writer from public, anon, authenticated;
grant usage on schema private to authenticated;
create function private.is_backup_writer() returns boolean language sql stable security definer set search_path=''
as $$ select exists(select from private.backup_writer where user_id=auth.uid()) $$;
revoke all on function private.is_backup_writer() from public,anon;
grant execute on function private.is_backup_writer() to authenticated;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('gaptrack-backups','gaptrack-backups',false,16777216,array['application/octet-stream']);
create policy writer_create on storage.objects for insert to authenticated with check (
  bucket_id='gaptrack-backups' and (select private.is_backup_writer())
  and name ~ '^v1/[0-9]{4}-[0-9]{2}-[0-9]{2}[.]cms$'
  and name='v1/'||to_char(now() at time zone 'UTC','YYYY-MM-DD')||'.cms'
);
create policy writer_read on storage.objects for select to authenticated using (
  bucket_id='gaptrack-backups' and (select private.is_backup_writer())
);
create policy writer_expire on storage.objects for delete to authenticated using (
  bucket_id='gaptrack-backups' and (select private.is_backup_writer())
  and created_at < now() - interval '31 days'
);
create policy prevent_overwrite on storage.objects as restrictive for update to authenticated,anon
 using(bucket_id<>'gaptrack-backups') with check(bucket_id<>'gaptrack-backups');
create policy minimum_retention on storage.objects as restrictive for delete to authenticated,anon
 using(bucket_id<>'gaptrack-backups' or created_at < now() - interval '31 days');
