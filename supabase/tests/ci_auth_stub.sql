-- Test-only stand-in for the Supabase auth identity interface.
-- Must never be applied to a real Supabase project.
create role anon nologin;
create role authenticated nologin;
create schema auth;
create table auth.users(id uuid primary key,raw_user_meta_data jsonb default '{}'::jsonb);
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
grant usage on schema auth to anon,authenticated;
grant execute on function auth.uid() to anon,authenticated;
insert into auth.users(id,raw_user_meta_data) values
('10000000-0000-0000-0000-000000000001','{"full_name":"Owner"}'),
('10000000-0000-0000-0000-000000000002','{"full_name":"Editor"}'),
('10000000-0000-0000-0000-000000000003','{"full_name":"Viewer"}'),
('10000000-0000-0000-0000-000000000004','{"full_name":"Outsider"}');
