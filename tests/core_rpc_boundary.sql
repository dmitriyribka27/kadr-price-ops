do $$
declare u uuid:=gen_random_uuid(); sid uuid:=gen_random_uuid(); r jsonb;
begin
 if has_function_privilege('anon','public.kadr_session()','execute') or not has_function_privilege('authenticated','public.kadr_session()','execute') then raise exception 'grant failure'; end if;
 begin
 insert into auth.users(id,aud,role,email) values(u,'authenticated','authenticated','rpc-test-'||u||'@example.invalid');
 insert into auth.sessions(id,user_id,created_at,updated_at) values(sid,u,now(),now());
 perform set_config('request.jwt.claim.sub',u::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated','session_id',sid)::text,true);
 begin perform public.kadr_session(); raise exception 'TEST_FAILED'; exception when insufficient_privilege then null; end;
 insert into kadr_private.app_users(auth_id,display_name,role,active) values(u,'Synthetic','admin',true);
 r:=public.kadr_session();
 if r->>'role'<>'admin' or (r->>'writes_enabled')::boolean then raise exception 'session response failure'; end if;
 if jsonb_typeof(public.kadr_read('orders'))<>'array' or jsonb_array_length(public.kadr_read('orders'))<>(select count(*) from kadr_private.orders) then raise exception 'read order count mismatch'; end if;
 begin perform public.kadr_read('import_rows'); raise exception 'TEST_FAILED'; exception when invalid_parameter_value then null; end;
 begin perform public.kadr_command('create_client',gen_random_uuid(),'{"name":"Synthetic"}'); raise exception 'TEST_FAILED'; exception when object_not_in_prerequisite_state then null; end;
 update kadr_private.app_users set active=false where auth_id=u;
 begin perform public.kadr_read('orders'); raise exception 'TEST_FAILED'; exception when insufficient_privilege then null; end;
 update kadr_private.app_users set active=true,role='viewer' where auth_id=u;
 begin perform public.kadr_command('create_client',gen_random_uuid(),'{"name":"Synthetic"}'); raise exception 'TEST_FAILED'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated','session_id',gen_random_uuid())::text,true);
 begin perform public.kadr_session(); raise exception 'TEST_FAILED'; exception when insufficient_privilege then null; end;
 raise exception 'ROLLBACK_TEST' using errcode='PZ001';
 exception when sqlstate 'PZ001' then if sqlerrm<>'ROLLBACK_TEST' then raise; end if; end;
 if exists(select 1 from auth.users where id=u) then raise exception 'rollback failed'; end if;
end $$;
select 'passed' rpc_smoke,(select writes_enabled from kadr_private.core_state) writes_enabled,(select count(*) from kadr_private.app_users) users;