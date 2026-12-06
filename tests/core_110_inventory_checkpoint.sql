-- CORE inventory checkpoint smoke. All synthetic writes and gate flip rollback.
do $$
declare aid uuid; sid uuid; d date:=(now() at time zone 'Asia/Tbilisi')::date;
test_sku text:='CORE-INVENTORY-ROLLBACK'; c jsonb;o jsonb;e jsonb;w jsonb; result jsonb;oldgate bool;
begin
 select u.auth_id,s.id into aid,sid from kadr_private.app_users u join auth.sessions s on s.user_id=u.auth_id where u.role='admin' and u.active order by s.created_at desc limit 1;
 if aid is null then raise exception 'no admin session';end if;
 select writes_enabled into oldgate from kadr_private.core_state;
 if oldgate then raise exception 'writes must be disabled';end if;
 begin
  perform set_config('request.jwt.claim.sub',aid::text,true);
  perform set_config('request.jwt.claims',jsonb_build_object('sub',aid,'role','authenticated','session_id',sid)::text,true);
  update kadr_private.core_state set writes_enabled=true where singleton;
  insert into kadr_private.material_skus(id,name,unit,history_complete) values(test_sku,'synthetic','sheet',false);
  if (select balance from kadr_private.stock_balances where id=test_sku) is not null then raise exception 'unknown balance leaked';end if;
  begin perform kadr_private.lock_stock(test_sku,1);raise exception 'unverified consumption allowed';
  exception when raise_exception then if sqlerrm<>'stock balance unverified or insufficient' then raise;end if;end;
  result:=public.kadr_command('record_inventory_count',gen_random_uuid(),jsonb_build_object('sku',test_sku,'counted_on',d,'quantity',20,'evidence','synthetic count'));
  if (select balance from kadr_private.stock_balances where id=test_sku)<>20 then raise exception 'count baseline failed';end if;
  begin perform public.kadr_command('record_inventory_count',gen_random_uuid(),jsonb_build_object('sku',test_sku,'counted_on',d,'quantity',19,'evidence','duplicate'));raise exception 'recount without reason allowed';
  exception when invalid_parameter_value then if sqlerrm<>'required text: reason' then raise;end if;end;
  perform public.kadr_command('record_inventory_count',gen_random_uuid(),jsonb_build_object('sku',test_sku,'counted_on',d,'quantity',20,'evidence','synthetic recount','reason','corrected physical check'));
  if (select count(*) from kadr_private.inventory_counts where sku=test_sku)<>2 then raise exception 'count history mismatch';end if;
  c:=public.kadr_command('create_client',gen_random_uuid(),'{"name":"synthetic"}');
  o:=public.kadr_command('create_order',gen_random_uuid(),jsonb_build_object('client_id',c->>'id','product','synthetic'));
  o:=public.kadr_command('agree_order_price',gen_random_uuid(),jsonb_build_object('id',o->>'id','expected_revision',1,'agreed_price',20,'evidence','synthetic'));
  e:=public.kadr_command('record_expense',gen_random_uuid(),jsonb_build_object('effective_date',d::text,'category','paper','fact_type','факт','amount',5,'accounting_kind','закупка / инструмент','money_movement','оплачено','evidence','synthetic'));
  perform public.kadr_command('record_receipt',gen_random_uuid(),jsonb_build_object('sku',test_sku,'received_on',d::text,'quantity',5,'cost',5,'expense_id',e->>'id','evidence','synthetic'));
  w:=public.kadr_command('record_writeoff',gen_random_uuid(),jsonb_build_object('sku',test_sku,'order_id',o->>'id','effective_date',d::text,'quantity',2,'unit_rate',1,'reason','synthetic','evidence','synthetic'));
  perform public.kadr_command('record_production',gen_random_uuid(),jsonb_build_object('sku',test_sku,'order_id',o->>'id','good_sheets',3,'waste_sheets',1,'printed_sides',6,'material_rate',1,'ink_rate',0.05,'rate_version','synthetic','evidence','synthetic'));
  if (select balance from kadr_private.stock_balances where id=test_sku)<>19 then raise exception 'post-count movement failed';end if;
  if (select balance from kadr_private.stock_balances where id='ESHANG-VINYL-A4')<>19 then raise exception 'real stock changed';end if;
  raise exception 'INVENTORY_ROLLBACK' using errcode='PZ001';
  exception when sqlstate 'PZ001' then if sqlerrm<>'INVENTORY_ROLLBACK' then raise;end if;
 end;
 if (select writes_enabled from kadr_private.core_state) is distinct from oldgate
    or exists(select 1 from kadr_private.material_skus where id=test_sku)
    or exists(select 1 from kadr_private.inventory_counts ic where ic.sku=test_sku)
 then raise exception 'failed to rollback';end if;
end $$;