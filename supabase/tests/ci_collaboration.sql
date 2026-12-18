begin;
set local role authenticated;
do $$
declare
  owner_id uuid:='10000000-0000-0000-0000-000000000001';
  editor_id uuid:='10000000-0000-0000-0000-000000000002';
  viewer_id uuid:='10000000-0000-0000-0000-000000000003';
  outsider_id uuid:='10000000-0000-0000-0000-000000000004';
  trip_id uuid; edit_code uuid; view_code uuid; revoked_code uuid;
  sample jsonb:='{"name":"測試旅程","budget":30000,"data":{"行李清單":[{"text":"充電器","amount":0,"done":false}]}}';
  version bigint;
begin
  if has_table_privilege('authenticated','public.travel_shared_trips','SELECT') then raise exception 'Direct table access allowed';end if;
  if has_function_privilege('anon','public.travel_get(uuid)','EXECUTE') then raise exception 'Anon RPC access allowed';end if;
  perform set_config('request.jwt.claim.sub',owner_id::text,true);
  trip_id:=public.travel_create(sample);
  if (public.travel_get(trip_id)->>'role')<>'owner' then raise exception 'Missing owner';end if;
  edit_code:=public.travel_invite(trip_id,'editor');
  view_code:=public.travel_invite(trip_id,'viewer');
  revoked_code:=public.travel_invite(trip_id,'viewer');
  perform public.travel_revoke_invites(trip_id);
  edit_code:=public.travel_invite(trip_id,'editor');
  view_code:=public.travel_invite(trip_id,'viewer');

  perform set_config('request.jwt.claim.sub',outsider_id::text,true);
  begin perform public.travel_get(trip_id);raise exception 'Outsider could read';exception when insufficient_privilege then null;end;
  begin perform public.travel_join(revoked_code);raise exception 'Revoked code accepted';exception when raise_exception then if sqlerrm<>'INVALID_INVITE' then raise;end if;end;

  perform set_config('request.jwt.claim.sub',editor_id::text,true);
  if public.travel_join(edit_code)<>trip_id then raise exception 'Editor join failed';end if;
  if (public.travel_get(trip_id)->>'role')<>'editor' then raise exception 'Editor role incorrect';end if;
  version:=public.travel_save(trip_id,1,sample);
  if version<>2 then raise exception 'Revision failed';end if;
  begin perform public.travel_save(trip_id,1,sample);raise exception 'Stale revision accepted';exception when raise_exception then if sqlerrm<>'REVISION_CONFLICT' then raise;end if;end;
  begin perform public.travel_invite(trip_id,'viewer');raise exception 'Editor could invite';exception when insufficient_privilege then null;end;
  begin perform public.travel_stop(trip_id);raise exception 'Editor could stop';exception when insufficient_privilege then null;end;

  perform set_config('request.jwt.claim.sub',viewer_id::text,true);
  perform public.travel_join(view_code);
  if (public.travel_get(trip_id)->>'role')<>'viewer' then raise exception 'Viewer role incorrect';end if;
  begin perform public.travel_save(trip_id,2,sample);raise exception 'Viewer could edit';exception when insufficient_privilege then null;end;

  perform set_config('request.jwt.claim.sub',outsider_id::text,true);
  begin perform public.travel_join(edit_code);raise exception 'Reused code accepted';exception when raise_exception then if sqlerrm<>'INVALID_INVITE' then raise;end if;end;

  perform set_config('request.jwt.claim.sub',owner_id::text,true);
  if (select count(*) from public.travel_members(trip_id))<>2 then raise exception 'Member count wrong';end if;
  perform public.travel_set_role(trip_id,editor_id,'viewer');
  perform set_config('request.jwt.claim.sub',editor_id::text,true);
  begin perform public.travel_save(trip_id,2,sample);raise exception 'Demoted editor could edit';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claim.sub',owner_id::text,true);
  perform public.travel_remove_member(trip_id,editor_id);
  perform set_config('request.jwt.claim.sub',editor_id::text,true);
  begin perform public.travel_get(trip_id);raise exception 'Removed member could read';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claim.sub',viewer_id::text,true);
  perform public.travel_leave(trip_id);
  begin perform public.travel_get(trip_id);raise exception 'Departed member could read';exception when insufficient_privilege then null;end;
  perform set_config('request.jwt.claim.sub',owner_id::text,true);
  perform public.travel_stop(trip_id);
  if exists(select 1 from public.travel_list()) then raise exception 'Stopped trip still listed';end if;
  raise notice 'Role, invite, revocation, concurrency and restricted table tests passed';
end;
$$;
rollback;
