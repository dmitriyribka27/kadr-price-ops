do $$
declare u uuid:=gen_random_uuid(); c jsonb; o jsonb; pay jsonb; oid text; sku text:='CORE-TEST-FINITE'; rev bigint; profit numeric; original_orders bigint:=(select count(*) from kadr_private.orders); original_payments bigint:=(select count(*) from kadr_private.payments);
begin
 begin
 insert into auth.users(id,aud,role,email) values(u,'authenticated','authenticated','core-invariants-'||u||'@example.invalid');
 insert into kadr_private.app_users(auth_id,display_name,role,active) values(u,'Synthetic','admin',true);
 perform set_config('request.jwt.claim.sub',u::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated')::text,true);
 update kadr_private.core_state set writes_enabled=true where singleton;
 c:=kadr_private.create_client(gen_random_uuid(),'{"name":"Synthetic"}');
 o:=kadr_private.create_order(gen_random_uuid(),jsonb_build_object('client_id',c->>'id','product','Synthetic'));
 oid:=o->>'id';
 o:=kadr_private.agree_order_price(gen_random_uuid(),jsonb_build_object('id',oid,'expected_revision',1,'agreed_price',100,'evidence','synthetic'));
 pay:=kadr_private.record_payment(gen_random_uuid(),jsonb_build_object('order_id',oid,'amount',60,'effective_date','2026-12-05','evidence','synthetic'));
 select revision into rev from kadr_private.orders where id=oid;
 if rev<>3 then raise exception 'revision after payment failed'; end if;
 begin perform kadr_private.amend_order_price(gen_random_uuid(),jsonb_build_object('id',oid,'expected_revision',rev,'agreed_price',50,'evidence','synthetic')); raise exception 'TEST_FAILED'; exception when others then if sqlerrm<>'amendment requires review or separate correction' then raise; end if; end;
 o:=kadr_private.amend_order_price(gen_random_uuid(),jsonb_build_object('id',oid,'expected_revision',rev,'agreed_price',120,'evidence','synthetic'));
 if (o->>'agreed_price')::numeric<>120 then raise exception 'amendment failed'; end if;
 begin insert into kadr_private.payments(id,order_id,amount,tips,reverses_id) values('PAY-TEST-BAD',oid,59,0,pay->>'id'); raise exception 'TEST_FAILED'; exception when others then if sqlerrm<>'invalid reversal' then raise; end if; end;
 insert into kadr_private.material_skus(id,name,unit,history_complete) values(sku,'Synthetic','лист',false);
 begin insert into kadr_private.stock_receipts(id,sku,quantity,status) values('IN-TEST-BAD',sku,'NaN'::numeric,'получено'); raise exception 'TEST_FAILED'; exception when check_violation then null; end;
 begin insert into kadr_private.production_batches(id,order_id,sku,good_sheets,waste_sheets,printed_sides,material_rate,material_mode,stock_consumption_mode,status) values('PR-TEST-BAD',oid,sku,2,1,7,1,'оценка','production','учтено'); raise exception 'TEST_FAILED'; exception when check_violation then null; end;
 insert into kadr_private.production_batches(id,order_id,sku,good_sheets,waste_sheets,printed_sides,material_rate,ink_rate,material_mode,stock_consumption_mode,status) values('PR-TEST-OK',oid,sku,2,1,3,1,0.1,'оценка','production','учтено');
 update kadr_private.orders set actual_cost_complete=true where id=oid;
 select actual_profit into profit from kadr_private.order_profit_verified where id=oid;
 if profit is not null then raise exception 'unverified profit leaked'; end if;
 update kadr_private.app_users set role='viewer' where auth_id=u;
 begin perform kadr_private.create_client(gen_random_uuid(),'{"name":"Forbidden"}'); raise exception 'TEST_FAILED'; exception when insufficient_privilege then null; end;
 raise exception 'CORE_ROLLBACK' using errcode='PZ001';
 exception when sqlstate 'PZ001' then if sqlerrm<>'CORE_ROLLBACK' then raise; end if; end;
 if exists(select 1 from auth.users where id=u) or exists(select 1 from kadr_private.material_skus where id=sku) or (select writes_enabled from kadr_private.core_state) or (select count(*) from kadr_private.orders)<>original_orders or (select count(*) from kadr_private.payments)<>original_payments then raise exception 'rollback failed'; end if;
end $$;
select 'passed' as invariants_smoke,(select count(*) from kadr_private.orders) as orders,(select writes_enabled from kadr_private.core_state) as writes_enabled;