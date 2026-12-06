DO $test$
DECLARE actor uuid; sid uuid; client jsonb; ord jsonb; lines jsonb; task jsonb; activity jsonb;
 rid uuid:=gen_random_uuid(); payload jsonb; duplicate jsonb; agreed jsonb;
 before_clients bigint;before_orders bigint;before_audit bigint;before_requests bigint;
begin
 select a.auth_id,s.id into actor,sid from kadr_private.app_users a join auth.sessions s on s.user_id=a.auth_id where a.active and a.role='admin' order by s.created_at desc limit 1;
 if actor is null then raise exception 'active admin session unavailable';end if;
 perform set_config('request.jwt.claim.sub',actor::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','session_id',sid)::text,true);
 if (select writes_enabled from kadr_private.core_state) IS DISTINCT FROM false then raise exception 'gate open before test';end if;
 select count(*) into before_clients from kadr_private.clients;
 select count(*) into before_orders from kadr_private.orders;
 select count(*) into before_audit from kadr_private.audit_log;
 select count(*) into before_requests from kadr_private.operation_requests;
 begin
  update kadr_private.core_state set writes_enabled=true where singleton;
  client:=public.kadr_command('create_client',gen_random_uuid(),jsonb_build_object('name','KADR synthetic test only'));
  ord:=public.kadr_command('create_order',gen_random_uuid(),jsonb_build_object('client_id',client->>'id','product','Synthetic draft order'));
  payload:=jsonb_build_object('order_id',ord->>'id','expected_revision',1,'evidence','synthetic rollback test','items',
   jsonb_build_array(jsonb_build_object('sku','PH10','description','Фото 10×15','quantity',10,'unit','шт','unit_price',0.5),
                     jsonb_build_object('description','Дизайн по договорённости','quantity',1,'unit','макет')));
  lines:=public.kadr_command('replace_order_items',rid,payload);
  if jsonb_array_length(lines->'items')<>2 or (lines->>'revision')::int<>2 then raise exception 'lines failed';end if;
  duplicate:=public.kadr_command('replace_order_items',rid,payload);
  if duplicate IS DISTINCT FROM lines then raise exception 'idempotency violation';end if;
  if (select count(*) from kadr_private.order_items where order_id=ord->>'id')<>2 then raise exception 'line rows invalid';end if;
  task:=public.kadr_command('create_task',gen_random_uuid(),jsonb_build_object('title','Позвонить клиенту','client_id',client->>'id','order_id',ord->>'id',
        'due_at','2026-12-08T12:00:00+04:00','evidence','synthetic rollback test'));
  if not exists(select 1 from kadr_private.calendar_events where id='task:'||(task->>'id')) then raise exception 'task missing from calendar';end if;
  activity:=public.kadr_command('record_client_activity',gen_random_uuid(),
   jsonb_build_object('client_id',client->>'id','order_id',ord->>'id','happened_at','2026-12-06T12:00:00+04:00',
     'channel','WhatsApp','kind','входящее','summary','Запросил информацию','evidence','synthetic rollback test'));
  if activity->>'client_id' IS DISTINCT FROM client->>'id' then raise exception 'activity linked incorrectly';end if;
  task:=public.kadr_command('update_task',gen_random_uuid(),jsonb_build_object('id',task->>'id','expected_revision',1,'status','выполнена','evidence','synthetic completion'));
  if exists(select 1 from kadr_private.calendar_events where id='task:'||(task->>'id')) then raise exception 'finished task still on calendar';end if;
  agreed:=public.kadr_command('agree_order_price',gen_random_uuid(),jsonb_build_object('id',ord->>'id','expected_revision',2,'agreed_price',5,'evidence','synthetic price'));
  begin
   perform public.kadr_command('replace_order_items',gen_random_uuid(),jsonb_build_object('order_id',ord->>'id',
    'expected_revision',3,'evidence','synthetic illegal edit','items','[]'::jsonb));
   raise exception 'COMPOSITION_EDIT_NOT_BLOCKED';
  exception when sqlstate '55000' then null;end;
  if (select count(*) from kadr_private.client_activities where order_id=ord->>'id')<>1 then raise exception 'activity missing';end if;
  if not exists(select 1 from kadr_private.order_items where order_id=ord->>'id' and price_snapshot->>'source'='manual quote')
  then raise exception 'price evidence missing';end if;
  raise exception 'KADR_TEST_ROLLBACK' using errcode='PZ001';
 exception when sqlstate 'PZ001' then
  if sqlerrm<>'KADR_TEST_ROLLBACK' then raise;end if;
 end;
 if (select writes_enabled from kadr_private.core_state) IS DISTINCT FROM false
 or (select count(*) from kadr_private.clients)<>before_clients
 or (select count(*) from kadr_private.orders)<>before_orders
 or (select count(*) from kadr_private.audit_log)<>before_audit
 or (select count(*) from kadr_private.operation_requests)<>before_requests
 or (select count(*) from kadr_private.crm_tasks)<>0
 or (select count(*) from kadr_private.client_activities)<>0
 or (select count(*) from kadr_private.order_items)<>0
 then raise exception 'rollback integrity violated';end if;
END $test$;