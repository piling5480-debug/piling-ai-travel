-- Trip collaboration (opt-in). Tables have no client-visible direct access.
-- Execute in the configured Supabase project before enabling the cloud UI.
begin;
create schema if not exists travel_private;
revoke all on schema travel_private from public, anon, authenticated;
create table public.travel_shared_trips (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  payload jsonb not null,
  revision bigint not null default 1,
  updated_at timestamptz not null default now()
);
create table public.travel_trip_members (
  trip_id uuid not null references public.travel_shared_trips(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('editor','viewer')),
  primary key (trip_id,user_id)
);
create table public.travel_trip_invites (
  code uuid primary key default gen_random_uuid(),
  trip_id uuid not null references public.travel_shared_trips(id) on delete cascade,
  role text not null check (role in ('editor','viewer')),
  expires_at timestamptz not null default (now()+interval '24 hours'),
  redeemed_at timestamptz,
  revoked boolean not null default false
);
alter table public.travel_shared_trips enable row level security;
alter table public.travel_trip_members enable row level security;
alter table public.travel_trip_invites enable row level security;
revoke all on public.travel_shared_trips,public.travel_trip_members,public.travel_trip_invites from public, anon, authenticated;

create function travel_private.member_role(p_id uuid) returns text
language sql stable security definer set search_path='' as $$
  select case when t.owner_id=auth.uid() then 'owner' else m.role end
  from public.travel_shared_trips t
  left join public.travel_trip_members m on m.trip_id=t.id and m.user_id=auth.uid()
  where t.id=p_id and auth.uid() is not null;
$$;
create function travel_private.require_owner(p_id uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
  if travel_private.member_role(p_id) is distinct from 'owner' then
    raise exception 'OWNER_REQUIRED' using errcode='42501';
  end if;
end;
$$;
create function travel_private.validate_trip(p jsonb) returns void
language plpgsql security definer set search_path='' as $$
declare k text; v jsonb; item jsonb;
begin
  if p is null or jsonb_typeof(p) is distinct from 'object'
     or octet_length(p::text)>1000000 or jsonb_typeof(p->'name') is distinct from 'string'
     or length(trim(p->>'name'))<1 or length(p->>'name')>500
     or jsonb_typeof(p->'budget') is distinct from 'number'
     or (p->>'budget')::numeric<0 or jsonb_typeof(p->'data') is distinct from 'object'
     or (p - array['name','budget','data']) <> '{}'::jsonb then
       raise exception 'INVALID_TRIP';
  end if;
  for k,v in select key,value from jsonb_each(p->'data') loop
    if k not in ('每日行程','景點收藏','交通票券','住宿管理','旅遊記帳','行李清單','旅行日記')
       or jsonb_typeof(v) is distinct from 'array' then raise exception 'INVALID_SECTION'; end if;
    if jsonb_array_length(v)>3000 then raise exception 'TOO_MANY_ITEMS'; end if;
    for item in select value from jsonb_array_elements(v) loop
      if jsonb_typeof(item) is distinct from 'object' or jsonb_typeof(item->'text') is distinct from 'string'
         or length(item->>'text')>20000
         or jsonb_typeof(item->'amount') is distinct from 'number' or (item->>'amount')::numeric<0
         or jsonb_typeof(item->'done') is distinct from 'boolean'
         or (item - array['text','amount','done']) <> '{}'::jsonb then raise exception 'INVALID_ITEM'; end if;
    end loop;
  end loop;
end;
$$;
revoke all on all functions in schema travel_private from public, anon, authenticated;

create function public.travel_create(p_payload jsonb) returns uuid
language plpgsql security definer set search_path='' as $$
declare new_id uuid;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED' using errcode='42501'; end if;
  perform travel_private.validate_trip(p_payload);
  if (select count(*) from public.travel_shared_trips where owner_id=auth.uid())>=100 then raise exception 'TRIP_LIMIT'; end if;
  insert into public.travel_shared_trips(owner_id,payload) values(auth.uid(),p_payload) returning id into new_id;
  return new_id;
end;
$$;
create function public.travel_list() returns table(id uuid,name text,role text,revision bigint,updated_at timestamptz)
language sql stable security definer set search_path='' as $$
  select t.id,t.payload->>'name',case when t.owner_id=auth.uid() then 'owner' else m.role end,t.revision,t.updated_at
  from public.travel_shared_trips t left join public.travel_trip_members m on m.trip_id=t.id and m.user_id=auth.uid()
  where auth.uid() is not null and (t.owner_id=auth.uid() or m.user_id=auth.uid())
  order by t.updated_at desc;
$$;
create function public.travel_get(p_id uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb; r text;
begin
  r:=travel_private.member_role(p_id);
  if r is null then raise exception 'MEMBER_REQUIRED' using errcode='42501'; end if;
  select jsonb_build_object('payload',payload,'role',r,'revision',revision) into result from public.travel_shared_trips where id=p_id;
  if result is null then raise exception 'NOT_FOUND'; end if;
  return result;
end;
$$;
create function public.travel_save(p_id uuid,p_revision bigint,p_payload jsonb) returns bigint
language plpgsql security definer set search_path='' as $$
declare r text; next_version bigint;
begin
  -- Serialise membership changes against writes using the trip row lock.
  perform 1 from public.travel_shared_trips where id=p_id for update;
  r:=travel_private.member_role(p_id);
  if r is null or r not in ('owner','editor') then raise exception 'EDITOR_REQUIRED' using errcode='42501'; end if;
  perform travel_private.validate_trip(p_payload);
  update public.travel_shared_trips set payload=p_payload,revision=revision+1,updated_at=now()
  where id=p_id and revision=p_revision returning revision into next_version;
  if next_version is null then raise exception 'REVISION_CONFLICT'; end if;
  return next_version;
end;
$$;
create function public.travel_invite(p_id uuid,p_role text) returns uuid
language plpgsql security definer set search_path='' as $$
declare token uuid;
begin
  perform 1 from public.travel_shared_trips where id=p_id for update;
  perform travel_private.require_owner(p_id);
  if p_role is null or p_role not in ('editor','viewer') then raise exception 'INVALID_ROLE'; end if;
  if (select count(*) from public.travel_trip_invites where trip_id=p_id and redeemed_at is null and not revoked and expires_at>now())>=30 then raise exception 'INVITE_LIMIT'; end if;
  insert into public.travel_trip_invites(trip_id,role) values(p_id,p_role) returning code into token;
  return token;
end;
$$;
create function public.travel_join(p_code uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare invitation public.travel_trip_invites%rowtype; trip_uuid uuid;
begin
  if auth.uid() is null then raise exception 'LOGIN_REQUIRED' using errcode='42501'; end if;
  select trip_id into trip_uuid from public.travel_trip_invites where code=p_code;
  if trip_uuid is null then raise exception 'INVALID_INVITE'; end if;
  perform 1 from public.travel_shared_trips where id=trip_uuid for update;
  select * into invitation from public.travel_trip_invites where code=p_code for update;
  if not found or invitation.revoked or invitation.redeemed_at is not null or invitation.expires_at<=now() then raise exception 'INVALID_INVITE'; end if;
  if travel_private.member_role(trip_uuid) is not null then return trip_uuid; end if;
  if (select count(*) from public.travel_trip_members where trip_id=trip_uuid)>=100 then raise exception 'MEMBER_LIMIT'; end if;
  insert into public.travel_trip_members(trip_id,user_id,role) values(trip_uuid,auth.uid(),invitation.role);
  update public.travel_trip_invites set redeemed_at=now() where code=p_code;
  return trip_uuid;
end;
$$;
create function public.travel_members(p_id uuid) returns table(user_id uuid,role text,display_name text)
language plpgsql security definer set search_path='' as $$
begin
  perform travel_private.require_owner(p_id);
  return query select m.user_id,m.role,coalesce(nullif(u.raw_user_meta_data->>'full_name',''),'旅伴 '||left(m.user_id::text,8))
    from public.travel_trip_members m join auth.users u on u.id=m.user_id where m.trip_id=p_id;
end;
$$;
create function public.travel_set_role(p_id uuid,p_user uuid,p_role text) returns void
language plpgsql security definer set search_path='' as $$
begin
  perform 1 from public.travel_shared_trips where id=p_id for update;
  perform travel_private.require_owner(p_id);
  if p_role is null or p_role not in ('editor','viewer') then raise exception 'INVALID_ROLE'; end if;
  update public.travel_trip_members set role=p_role where trip_id=p_id and user_id=p_user;
  if not found then raise exception 'NOT_MEMBER'; end if;
end;
$$;
create function public.travel_remove_member(p_id uuid,p_user uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
  perform 1 from public.travel_shared_trips where id=p_id for update;
  perform travel_private.require_owner(p_id);
  delete from public.travel_trip_members where trip_id=p_id and user_id=p_user;
end;
$$;
create function public.travel_revoke_invites(p_id uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
  perform 1 from public.travel_shared_trips where id=p_id for update;
  perform travel_private.require_owner(p_id);
  update public.travel_trip_invites set revoked=true where trip_id=p_id and redeemed_at is null;
end;
$$;
create function public.travel_leave(p_id uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
  if auth.uid() is null or travel_private.member_role(p_id) is null or travel_private.member_role(p_id)='owner' then raise exception 'MEMBER_REQUIRED' using errcode='42501'; end if;
  perform 1 from public.travel_shared_trips where id=p_id for update;
  delete from public.travel_trip_members where trip_id=p_id and user_id=auth.uid();
end;
$$;
create function public.travel_stop(p_id uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
  perform 1 from public.travel_shared_trips where id=p_id for update;
  perform travel_private.require_owner(p_id);
  delete from public.travel_shared_trips where id=p_id;
end;
$$;

-- Do not expose unchecked RPCs to anon/public, especially on projects with permissive defaults.
revoke all on function public.travel_create(jsonb),public.travel_list(),public.travel_get(uuid),public.travel_save(uuid,bigint,jsonb),public.travel_invite(uuid,text),public.travel_join(uuid),public.travel_members(uuid),public.travel_set_role(uuid,uuid,text),public.travel_remove_member(uuid,uuid),public.travel_revoke_invites(uuid),public.travel_leave(uuid),public.travel_stop(uuid) from public,anon,authenticated;
grant execute on function public.travel_create(jsonb),public.travel_list(),public.travel_get(uuid),public.travel_save(uuid,bigint,jsonb),public.travel_invite(uuid,text),public.travel_join(uuid),public.travel_members(uuid),public.travel_set_role(uuid,uuid,text),public.travel_remove_member(uuid,uuid),public.travel_revoke_invites(uuid),public.travel_leave(uuid),public.travel_stop(uuid) to authenticated;
commit;
