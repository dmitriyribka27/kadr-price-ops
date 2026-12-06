CREATE OR REPLACE FUNCTION public.kadr_selftest()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid; c jsonb; o jsonb; x jsonb;
orders_before bigint; clients_before bigint; payments_before bigint;
requests_before bigint; audits_before bigint;
begin
 perform kadr_private.require_session(false);
 actor:=auth.uid();
 if not exists(select 1 from kadr_private.app_users where auth_id=actor and role='admin' and active)
 then raise exception 'admin required' using errcode='42501';end if;
 if (select writes_enabled from kadr_private.core_state) is distinct from false
 then raise exception 'selftest requires closed write gate';end if;
 select count(*) into orders_before from kadr_private.orders;
 select count(*) into clients_before from kadr_private.clients;
 select count(*) into payments_before from kadr_private.payments;
 select count(*) into requests_before from kadr_private.operation_requests;
 select count(*) into audits_before from kadr_private.audit_log;
 perform pg_advisory_xact_lock(hashtextextended('kadr-core-selftest',0));
 begin
  update kadr_private.core_state set writes_enabled=true where singleton and writes_enabled=false;
  if not found then raise exception 'failed to unlock transactional selftest';end if;
  c:=public.kadr_command('create_client',gen_random_uuid(),
   jsonb_build_object('name','CORE HTTP rollback test'));
  o:=public.kadr_command('create_order',gen_random_uuid(),
   jsonb_build_object('client_id',c->>'id','product','synthetic rollback test','parameters','do not produce'));
  o:=public.kadr_command('agree_order_price',gen_random_uuid(),
   jsonb_build_object('id',o->>'id','expected_revision',1,'agreed_price',10.00,'evidence','automated rollback smoke'));
  x:=public.kadr_command('record_payment',gen_random_uuid(),
   jsonb_build_object('order_id',o->>'id','amount',11.00,'effective_date',(clock_timestamp() at time zone 'Asia/Tbilisi')::date,'evidence','automated rollback smoke'));
  if (x->>'tips')::numeric <> 1.00 then raise exception 'payment split mismatch';end if;
  if (select count(*) from kadr_private.orders where id=o->>'id')<>1
  then raise exception 'new order not visible within transaction';end if;
  raise exception 'KADR_EXPECTED_ROLLBACK' using errcode='PZ001';
 exception when sqlstate 'PZ001' then
  if sqlerrm <> 'KADR_EXPECTED_ROLLBACK' then raise;end if;
 end;
 if (select writes_enabled from kadr_private.core_state) is distinct from false
 or (select count(*) from kadr_private.orders)<>orders_before
 or (select count(*) from kadr_private.clients)<>clients_before
 or (select count(*) from kadr_private.payments)<>payments_before
 or (select count(*) from kadr_private.operation_requests)<>requests_before
 or (select count(*) from kadr_private.audit_log)<>audits_before
 then raise exception 'selftest rollback integrity violation';end if;
 return jsonb_build_object('ok',true,'role','admin','write_gate','closed',
 'verified','client+order+price+payment+tips+audit rollback',
 'operations',4,'persistent_records_added',0,'auth','live session required',
 'as_of',clock_timestamp());
end $function$
;
revoke all on function public.kadr_selftest() from public,anon,authenticated;
grant execute on function public.kadr_selftest() to authenticated;
