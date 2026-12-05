-- CORE functional smoke: synthetic modules + immutable facts, all rolled back.
do $$
declare actor uuid; sid uuid; before_orders int; before_content int; before_design int; before_metrics int; before_decisions int;
c jsonb; o jsonb; d jsonb; x jsonb; post jsonb; metric_out jsonb; decision_out jsonb; today_ge date:=(clock_timestamp() at time zone 'Asia/Tbilisi')::date;
begin
 select u.auth_id,s.id into actor,sid from kadr_private.app_users u join auth.sessions s on s.user_id=u.auth_id where u.role='admin' and u.active order by s.created_at desc limit 1;
 if actor is null or (select writes_enabled from kadr_private.core_state) then raise exception 'admin session or closed gate required';end if;
 select count(*) into before_orders from kadr_private.orders;
 select count(*) into before_content from kadr_private.content_records;
 select count(*) into before_design from kadr_private.design_tasks;
 select count(*) into before_metrics from kadr_private.content_metrics;
 select count(*) into before_decisions from kadr_private.decisions;
 begin
 perform set_config('request.jwt.claim.sub',actor::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','session_id',sid)::text,true);
 update kadr_private.core_state set writes_enabled=true where singleton;
 c:=public.kadr_command('create_client',gen_random_uuid(),'{"name":"synthetic module"}');
 o:=public.kadr_command('create_order',gen_random_uuid(),jsonb_build_object('client_id',c->>'id','product','synthetic'));
 d:=public.kadr_command('create_design_task',gen_random_uuid(),jsonb_build_object('order_id',o->>'id','title','synthetic design','deadline','2026-12-10T11:00:00+04:00'));
 if d->>'status'<>'Новая' or not exists(select 1 from kadr_private.calendar_events e where e.source_id=d->>'id') then raise exception 'design/calendar create error';end if;
 begin perform public.kadr_command('update_design_task',gen_random_uuid(),jsonb_build_object('id',d->>'id','expected_revision',99,'status','Завершено','evidence','synthetic'));raise exception 'stale design write accepted';
 exception when serialization_failure then null;end;
 x:=public.kadr_command('update_design_task',gen_random_uuid(),jsonb_build_object('id',d->>'id','expected_revision',1,'status','Завершено','evidence','synthetic'));
 if x->>'status'<>'Завершено' then raise exception 'design completion missing';end if;
 post:=public.kadr_command('create_content',gen_random_uuid(),jsonb_build_object('platform','Threads','topic','synthetic post','effective_date',today_ge));
 if post->>'status'<>'запланировано' then raise exception 'automatic publication error';end if;
 begin perform public.kadr_command('record_content_metrics',gen_random_uuid(),jsonb_build_object('content_id',post->>'id','measured_on',today_ge,'views',1,'source','synthetic'));raise exception 'metrics for draft accepted';
 exception when raise_exception then if sqlerrm<>'metrics require published content and valid observation date' then raise;end if;end;
 x:=public.kadr_command('update_content',gen_random_uuid(),jsonb_build_object('id',post->>'id','expected_revision',1,'status','опубликовано','effective_date',today_ge,'evidence','synthetic'));
 metric_out:=public.kadr_command('record_content_metrics',gen_random_uuid(),jsonb_build_object('content_id',post->>'id','measured_on',today_ge,'views',120,'reactions',9,'source','synthetic'));
 if (metric_out->>'views')::bigint<>120 then raise exception 'metrics mismatch';end if;
 begin update kadr_private.content_metrics set views=1 where id=(metric_out->>'id')::uuid;raise exception 'immutable metric mutated';
 exception when object_not_in_prerequisite_state then null;end;
 decision_out:=public.kadr_command('record_decision',gen_random_uuid(),jsonb_build_object('effective_date',today_ge,'area','synthetic','decision','synthetic policy','source','owner proof'));
 begin delete from kadr_private.decisions dd where dd.id=decision_out->>'id';raise exception 'immutable decision removed';
 exception when object_not_in_prerequisite_state then null;end;
 if jsonb_typeof(public.kadr_read('calendar'))<>'array' or jsonb_typeof(public.kadr_read('content_metrics'))<>'array' then raise exception 'RPC read failure';end if;
 update kadr_private.app_users set role='viewer' where auth_id=actor;
 begin perform public.kadr_command('record_decision',gen_random_uuid(),jsonb_build_object('effective_date',today_ge,'area','x','decision','x','source','x'));raise exception 'viewer write accepted';
 exception when insufficient_privilege then null;end;
 raise exception 'MODULES_ROLLBACK' using errcode='PZ001';
 exception when sqlstate 'PZ001' then if sqlerrm<>'MODULES_ROLLBACK' then raise;end if;end;
 if (select writes_enabled from kadr_private.core_state)
 or (select role from kadr_private.app_users where auth_id=actor)<>'admin'
 or (select count(*) from kadr_private.orders)<>before_orders
 or (select count(*) from kadr_private.design_tasks)<>before_design
 or (select count(*) from kadr_private.content_records)<>before_content
 or (select count(*) from kadr_private.content_metrics)<>before_metrics
 or (select count(*) from kadr_private.decisions)<>before_decisions then raise exception 'rollback failed';end if;
end $$;