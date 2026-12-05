-- KADR CORE 1.1 full command contract smoke.
-- All synthetic writes, temporary gate flip and role changes roll back inside a subtransaction.
-- PostgreSQL nextval is nontransactional; ID gaps are expected. No real order is changed.
do $$
declare a uuid; sid uuid; oldgate boolean; orders_before integer; payments_before integer; audits_before integer;
c jsonb; o jsonb; x jsonb; pay jsonb; expense jsonb; receipt jsonb; wr jsonb; production jsonb;
oid text; stock_id text:='CORE-CONTRACT-SMOKE-STOCK'; req uuid:=gen_random_uuid(); rev bigint;
begin
 select au.auth_id,s.id into a,sid from kadr_private.app_users au join auth.sessions s on s.user_id=au.auth_id where au.active and au.role='admin' order by s.created_at desc limit 1;
 if a is null or sid is null then raise exception 'admin session required';end if;
 select writes_enabled into oldgate from kadr_private.core_state;
 if oldgate then raise exception 'smoke requires safe closed gate';end if;
 select count(*) into orders_before from kadr_private.orders;
 select count(*) into payments_before from kadr_private.payments;
 select count(*) into audits_before from kadr_private.audit_log;
 begin
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'role','authenticated','session_id',sid)::text,true);
 begin perform public.kadr_command('create_client',gen_random_uuid(),'{"name":"gate check"}'::jsonb);raise exception 'closed gate bypass';
 exception when object_not_in_prerequisite_state then null;end;
 update kadr_private.core_state set writes_enabled=true where singleton;
 c:=public.kadr_command('create_client',req,'{"name":"synthetic only"}'::jsonb);
 x:=public.kadr_command('create_client',req,'{"name":"synthetic only"}'::jsonb);
 if x is distinct from c then raise exception 'idempotency replay failed';end if;
 begin perform public.kadr_command('create_client',req,'{"name":"different"}'::jsonb);raise exception 'request payload changed unnoticed';
 exception when unique_violation then null;end;
 o:=public.kadr_command('create_order',gen_random_uuid(),jsonb_build_object('client_id',c->>'id','product','synthetic contract','proposed_price',120));oid:=o->>'id';
 o:=public.kadr_command('update_order',gen_random_uuid(),jsonb_build_object('id',oid,'expected_revision',1,'next_action','send sample'));
 begin perform public.kadr_command('update_order',gen_random_uuid(),jsonb_build_object('id',oid,'expected_revision',1,'next_action','wrong revision'));raise exception 'stale revision accepted';
 exception when serialization_failure then null;end;
 o:=public.kadr_command('agree_order_price',gen_random_uuid(),jsonb_build_object('id',oid,'expected_revision',2,'agreed_price',100,'evidence','synthetic'));
 o:=public.kadr_command('amend_order_price',gen_random_uuid(),jsonb_build_object('id',oid,'expected_revision',3,'agreed_price',120,'evidence','synthetic'));
 pay:=public.kadr_command('record_payment',gen_random_uuid(),jsonb_build_object('order_id',oid,'amount',127,'effective_date','2026-12-06','evidence','synthetic'));
 if (select tips from kadr_private.payments where id=pay->>'id')<>7 then raise exception 'tip calculation failed';end if;
 select revision into rev from kadr_private.orders where id=oid;
 o:=public.kadr_command('change_order_status',gen_random_uuid(),jsonb_build_object('id',oid,'expected_revision',rev,'status','Оплачена','evidence','synthetic'));
 insert into kadr_private.material_skus(id,name,unit,history_complete) values(stock_id,'contract test stock','sheet',true);
 expense:=public.kadr_command('record_expense',gen_random_uuid(),jsonb_build_object('effective_date','2026-12-06','category','synthetic paper','fact_type','факт','amount',30,'accounting_kind','закупка / инструмент','money_movement','оплачено','evidence','synthetic'));
 receipt:=public.kadr_command('record_receipt',gen_random_uuid(),jsonb_build_object('sku',stock_id,'received_on','2026-12-06','quantity',100,'cost',30,'expense_id',expense->>'id','evidence','synthetic'));
 wr:=public.kadr_command('record_writeoff',gen_random_uuid(),jsonb_build_object('sku',stock_id,'order_id',oid,'effective_date','2026-12-06','quantity',6,'unit_rate',0.30,'reason','synthetic','evidence','synthetic'));
 production:=public.kadr_command('record_production',gen_random_uuid(),jsonb_build_object('sku',stock_id,'order_id',oid,'good_sheets',5,'waste_sheets',1,'printed_sides',11,'material_rate',0.30,'ink_rate',0.10,'rate_version','synthetic','writeoff_ids',jsonb_build_array(wr->>'id'),'evidence','synthetic'));
 if (select balance from kadr_private.stock_balances where id=stock_id)<>94 then raise exception 'balance calculation failed';end if;
 if (select received from kadr_private.order_financials where id=oid)<>127 then raise exception 'payment allocation failed';end if;
 x:=public.kadr_command('reverse_payment',gen_random_uuid(),jsonb_build_object('payment_id',pay->>'id','effective_date','2026-12-06','evidence','synthetic'));
 if (select received from kadr_private.order_financials where id=oid)<>0 then raise exception 'full payment reversal failed';end if;
 update kadr_private.app_users set role='viewer' where auth_id=a;
 if jsonb_typeof(public.kadr_read('orders'))<>'array' then raise exception 'viewer read denied';end if;
 begin perform public.kadr_command('create_client',gen_random_uuid(),'{"name":"viewer attempted write"}'::jsonb);raise exception 'viewer write accepted';
 exception when insufficient_privilege then null;end;
 raise exception 'CONTRACT_ROLLBACK' using errcode='PZ001';
 exception when sqlstate 'PZ001' then if sqlerrm<>'CONTRACT_ROLLBACK' then raise;end if;end;
 if (select count(*) from kadr_private.orders)<>orders_before
    or (select count(*) from kadr_private.payments)<>payments_before
    or (select count(*) from kadr_private.audit_log)<>audits_before
    or (select writes_enabled from kadr_private.core_state) is distinct from oldgate
    or exists(select 1 from kadr_private.material_skus where id=stock_id)
    or (select role from kadr_private.app_users where auth_id=a)<>'admin' then
   raise exception 'rollback did not restore live state';
 end if;
end $$;
