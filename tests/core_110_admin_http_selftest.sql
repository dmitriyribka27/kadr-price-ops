-- Owner-only HTTPS selftest verified from SQL without exposing tokens.
-- Requires a real active admin session; all writes inside selftest roll back.
do $$
declare actor uuid; sid uuid; data jsonb; orders_before integer; payment_before integer;
begin
 select a.auth_id,s.id into actor,sid from kadr_private.app_users a
 join auth.sessions s on s.user_id=a.auth_id
 where a.active and a.role='admin' order by s.created_at desc limit 1;
 if actor is null or sid is null then raise exception 'admin session missing';end if;
 if has_function_privilege('anon','public.kadr_selftest()','execute')
 then raise exception 'anonymous selftest unexpectedly executable';end if;
 select count(*) into orders_before from kadr_private.orders;
 select count(*) into payment_before from kadr_private.payments;
 perform set_config('request.jwt.claim.sub',actor::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','session_id',sid)::text,true);
 data:=public.kadr_selftest();
 if (data->>'ok')::boolean is distinct from true
 or (data->>'persistent_records_added')::int<>0 then raise exception 'bad diagnostic result';end if;
 if (select writes_enabled from kadr_private.core_state)
 or (select count(*) from kadr_private.orders)<>orders_before
 or (select count(*) from kadr_private.payments)<>payment_before
 then raise exception 'selftest touched real data';end if;
end $$;
