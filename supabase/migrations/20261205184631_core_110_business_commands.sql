
-- All commands remain private. No production write gate changes.
create function kadr_private.check_keys(p jsonb, allowed text[]) returns void language plpgsql immutable set search_path='' as $$
begin
 if jsonb_typeof(p) is distinct from 'object' or exists(select 1 from jsonb_object_keys(p) k where not(k=any(allowed))) then raise exception 'invalid or unknown command fields' using errcode='22023'; end if;
end $$;
create function kadr_private.require_text(p jsonb,k text) returns text language plpgsql immutable set search_path='' as $$
begin
 if jsonb_typeof(p->k) is distinct from 'string' or nullif(btrim(p->>k),'') is null then raise exception 'required text: %',k using errcode='22023'; end if;
 return btrim(p->>k);
end $$;
create or replace function kadr_private.require_actor(p_write boolean) returns uuid language plpgsql set search_path='' as $$
declare a uuid:=auth.uid(); r text; enabled boolean;
begin
 select role into r from kadr_private.app_users where auth_id=a and active for share;
 if not found or a is null or (p_write and r not in ('admin','operator')) then raise exception 'access denied' using errcode='42501'; end if;
 if p_write then
  select writes_enabled into enabled from kadr_private.core_state where singleton for share;
  if enabled is distinct from true then raise exception 'cutover not enabled' using errcode='55000'; end if;
 end if;
 return a;
end $$;
create function kadr_private.lock_order(p jsonb) returns kadr_private.orders language plpgsql set search_path='' as $$
declare o kadr_private.orders%rowtype;
begin
 select * into strict o from kadr_private.orders where id=p->>'id' for update;
 if o.revision is distinct from (p->>'expected_revision')::bigint then raise exception 'revision conflict' using errcode='40001'; end if;
 return o;
end $$;
create function kadr_private.create_client(p_request uuid,p jsonb) returns jsonb language plpgsql set search_path='' as $$
declare a uuid; replay jsonb; c kadr_private.clients%rowtype; contact_value text;
begin
 a:=kadr_private.require_actor(true); replay:=kadr_private.begin_request(p_request,a,'create_client',p); if replay is not null then return replay; end if;
 perform kadr_private.check_keys(p,array['name','contact','channel','additional_contacts']);
 contact_value:=nullif(btrim(p->>'contact'),'');
 if contact_value is not null then
  perform pg_advisory_xact_lock(hashtextextended(lower(contact_value),0));
  if exists(select 1 from kadr_private.clients where lower(btrim(contact))=lower(contact_value)) then raise exception 'contact already exists; select existing client' using errcode='23505'; end if;
 end if;
 insert into kadr_private.clients(name,contact,channel,additional_contacts) values(kadr_private.require_text(p,'name'),contact_value,p->>'channel',p->>'additional_contacts') returning * into c;
 return kadr_private.finish_request(p_request,a,'create_client','client',c.id::text,null,to_jsonb(c));
end $$;
create function kadr_private.agree_order_price(p_request uuid,p jsonb) returns jsonb language plpgsql set search_path='' as $$
declare a uuid; replay jsonb; old kadr_private.orders%rowtype; o kadr_private.orders%rowtype; amt numeric; evidence text;
begin
 a:=kadr_private.require_actor(true); replay:=kadr_private.begin_request(p_request,a,'agree_order_price',p); if replay is not null then return replay; end if;
 perform kadr_private.check_keys(p,array['id','expected_revision','agreed_price','price_version','evidence']);
 old:=kadr_private.lock_order(p); amt:=kadr_private.money(p->'agreed_price'); evidence:=kadr_private.require_text(p,'evidence');
 if amt is null or old.agreed_price is not null or old.status not in ('Новая','Уточняем','Расчёт отправлен','Ждём ответа','Согласована','Отложено') then raise exception 'price cannot be agreed here; explicit amendment required'; end if;
 update kadr_private.orders set agreed_price=amt,price_version=nullif(p->>'price_version',''),status='Согласована',revision=revision+1,updated_at=now() where id=old.id returning * into o;
 return kadr_private.finish_request(p_request,a,'agree_order_price','order',o.id,to_jsonb(old),to_jsonb(o));
end $$;
create function kadr_private.change_order_status(p_request uuid,p jsonb) returns jsonb language plpgsql set search_path='' as $$
declare a uuid; replay jsonb; old kadr_private.orders%rowtype; o kadr_private.orders%rowtype; target text; allowed boolean; f record;
begin
 a:=kadr_private.require_actor(true); replay:=kadr_private.begin_request(p_request,a,'change_order_status',p); if replay is not null then return replay; end if;
 perform kadr_private.check_keys(p,array['id','expected_revision','status','evidence']);
 old:=kadr_private.lock_order(p); target:=kadr_private.require_text(p,'status'); perform kadr_private.require_text(p,'evidence');
 allowed:=case old.status
 when 'Новая' then target in ('Уточняем','Расчёт отправлен','Ждём ответа','Отложено','Закрыта без заказа')
 when 'Уточняем' then target in ('Расчёт отправлен','Ждём ответа','Отложено','Закрыта без заказа')
 when 'Расчёт отправлен' then target in ('Уточняем','Ждём ответа','Отложено','Закрыта без заказа')
 when 'Ждём ответа' then target in ('Уточняем','Расчёт отправлен','Отложено','Закрыта без заказа')
 when 'Отложено' then target in ('Уточняем','Расчёт отправлен','Ждём ответа','Закрыта без заказа','В работе')
 when 'Согласована' then target in ('Оплачена','В работе','Отложено','Закрыта без заказа')
 when 'Оплачена' then target in ('В работе','Отложено')
 when 'В работе' then target in ('Готова','Отложено')
 when 'Готова' then target in ('Выдана','В работе')
 else false end;
 if not allowed then raise exception 'status transition not allowed'; end if;
 select * into strict f from kadr_private.order_financials where id=old.id;
 if target='Оплачена' and (old.agreed_price is null or f.order_payment<old.agreed_price) then raise exception 'payment not confirmed'; end if;
 if target='В работе' and old.agreed_price is null then raise exception 'agreed price required'; end if;
 if target='Закрыта без заказа' and (old.agreed_price is not null or f.received<>0 or exists(select 1 from kadr_private.production_batches where order_id=old.id)) then raise exception 'existing order requires cancellation workflow'; end if;
 update kadr_private.orders set status=target,revision=revision+1,updated_at=now() where id=old.id returning * into o;
 return kadr_private.finish_request(p_request,a,'change_order_status','order',o.id,to_jsonb(old),to_jsonb(o));
end $$;
create function kadr_private.reverse_payment(p_request uuid,p jsonb) returns jsonb language plpgsql set search_path='' as $$
declare a uuid; replay jsonb; original kadr_private.payments%rowtype; v kadr_private.payments%rowtype;
begin
 a:=kadr_private.require_actor(true); replay:=kadr_private.begin_request(p_request,a,'reverse_payment',p); if replay is not null then return replay; end if;
 perform kadr_private.check_keys(p,array['payment_id','effective_date','evidence','external_id','note']);
 if not exists(select 1 from kadr_private.app_users where auth_id=a and role='admin') then raise exception 'admin required' using errcode='42501'; end if;
 select * into strict original from kadr_private.payments where id=p->>'payment_id';
 perform 1 from kadr_private.orders where id=original.order_id for update;
 if original.reverses_id is not null or exists(select 1 from kadr_private.payments where reverses_id=original.id) then raise exception 'payment already reversed or is a reversal'; end if;
 insert into kadr_private.payments(id,order_id,effective_date,amount,tips,method,payment_type,evidence,note,external_id,request_key,reverses_id)
 values(kadr_private.next_id('PAY','kadr_private.payment_number'::regclass),original.order_id,kadr_private.require_text(p,'effective_date')::date,original.amount,original.tips,original.method,'сторно',kadr_private.require_text(p,'evidence'),p->>'note',nullif(p->>'external_id',''),p_request::text,original.id) returning * into v;
 return kadr_private.finish_request(p_request,a,'reverse_payment','payment',v.id,null,to_jsonb(v));
end $$;
create function kadr_private.record_expense(p_request uuid,p jsonb) returns jsonb language plpgsql set search_path='' as $$
declare a uuid; replay jsonb; v kadr_private.expenses%rowtype; typ text; kind text; move text; oid text;
begin
 a:=kadr_private.require_actor(true); replay:=kadr_private.begin_request(p_request,a,'record_expense',p); if replay is not null then return replay; end if;
 perform kadr_private.check_keys(p,array['order_id','effective_date','category','fact_type','amount','accounting_kind','money_movement','evidence','note','external_id']);
 typ:=kadr_private.require_text(p,'fact_type'); kind:=kadr_private.require_text(p,'accounting_kind'); move:=kadr_private.require_text(p,'money_movement'); oid:=nullif(p->>'order_id','');
 if typ not in ('факт','оценка') or kind not in ('прямой расход','закупка / инструмент','общий расход') or move not in ('оплачено','нет — потребление','не подтверждено') then raise exception 'invalid expense classification'; end if;
 if (typ='оценка' and move<>'не подтверждено') or (typ='факт' and move='не подтверждено') or (kind='прямой расход' and oid is null) then raise exception 'inconsistent expense classification'; end if;
 if oid is not null then perform 1 from kadr_private.orders where id=oid for update; if not found then raise exception 'unknown order'; end if; end if;
 insert into kadr_private.expenses(id,order_id,effective_date,category,fact_type,amount,accounting_kind,money_movement,evidence,note,external_id,request_key)
 values(kadr_private.next_id('COST','kadr_private.expense_number'::regclass),oid,kadr_private.require_text(p,'effective_date')::date,kadr_private.require_text(p,'category'),typ,kadr_private.money(p->'amount'),kind,move,kadr_private.require_text(p,'evidence'),p->>'note',nullif(p->>'external_id',''),p_request::text) returning * into v;
 return kadr_private.finish_request(p_request,a,'record_expense','expense',v.id,null,to_jsonb(v));
end $$;
create function kadr_private.lock_stock(p_sku text,p_consumption numeric) returns void language plpgsql set search_path='' as $$
declare b record;
begin
 perform 1 from kadr_private.material_skus where id=p_sku for update;
 if not found then raise exception 'unknown stock SKU'; end if;
 select * into strict b from kadr_private.stock_balances where id=p_sku;
 if p_consumption>0 and b.history_complete and (b.balance is null or b.balance<p_consumption) then raise exception 'stock balance insufficient or incomplete'; end if;
end $$;
create function kadr_private.record_receipt(p_request uuid,p jsonb) returns jsonb language plpgsql set search_path='' as $$
declare a uuid; replay jsonb; v kadr_private.stock_receipts%rowtype; e kadr_private.expenses%rowtype; sku_id text; amt numeric;
begin
 a:=kadr_private.require_actor(true); replay:=kadr_private.begin_request(p_request,a,'record_receipt',p); if replay is not null then return replay; end if;
 perform kadr_private.check_keys(p,array['sku','received_on','quantity','cost','expense_id','evidence','note']);
 sku_id:=kadr_private.require_text(p,'sku'); amt:=kadr_private.money(p->'cost');
 select * into strict e from kadr_private.expenses where id=p->>'expense_id' for update;
 if e.fact_type<>'факт' or e.accounting_kind<>'закупка / инструмент' or e.money_movement<>'оплачено' or amt is null or amt+coalesce((select sum(cost) from kadr_private.stock_receipts where expense_id=e.id and status='получено'),0)>e.amount then raise exception 'receipt not backed by purchase or exceeds cost'; end if;
 perform kadr_private.lock_stock(sku_id,0);
 insert into kadr_private.stock_receipts(id,sku,received_on,quantity,cost,expense_id,status,evidence,note)
 values(kadr_private.next_id('IN','kadr_private.receipt_number'::regclass),sku_id,kadr_private.require_text(p,'received_on')::date,(p->>'quantity')::numeric,amt,e.id,'получено',kadr_private.require_text(p,'evidence'),p->>'note') returning * into v;
 return kadr_private.finish_request(p_request,a,'record_receipt','receipt',v.id,null,to_jsonb(v));
end $$;
create function kadr_private.record_writeoff(p_request uuid,p jsonb) returns jsonb language plpgsql set search_path='' as $$
declare a uuid; replay jsonb; v kadr_private.stock_writeoffs%rowtype; sku_id text; oid text; qty numeric; rate numeric;
begin
 a:=kadr_private.require_actor(true); replay:=kadr_private.begin_request(p_request,a,'record_writeoff',p); if replay is not null then return replay; end if;
 perform kadr_private.check_keys(p,array['sku','order_id','effective_date','quantity','unit_rate','reason','evidence','note']);
 sku_id:=kadr_private.require_text(p,'sku'); oid:=nullif(p->>'order_id',''); qty:=(p->>'quantity')::numeric; rate:=(p->>'unit_rate')::numeric;
 if qty is null or qty<=0 or qty::text in ('NaN','Infinity','-Infinity') or (rate is not null and (rate<0 or rate::text in ('NaN','Infinity','-Infinity'))) then raise exception 'invalid quantity or rate'; end if;
 if oid is not null then perform 1 from kadr_private.orders where id=oid for update; if not found then raise exception 'unknown order'; end if; end if;
 perform kadr_private.lock_stock(sku_id,qty);
 insert into kadr_private.stock_writeoffs(id,sku,order_id,effective_date,quantity,unit_rate,reason,evidence,status,note)
 values(kadr_private.next_id('WR','kadr_private.writeoff_number'::regclass),sku_id,oid,kadr_private.require_text(p,'effective_date')::date,qty,rate,kadr_private.require_text(p,'reason'),kadr_private.require_text(p,'evidence'),'списано',p->>'note') returning * into v;
 return kadr_private.finish_request(p_request,a,'record_writeoff','writeoff',v.id,null,to_jsonb(v));
end $$;
create function kadr_private.record_production(p_request uuid,p jsonb) returns jsonb language plpgsql set search_path='' as $$
declare a uuid; replay jsonb; v kadr_private.production_batches%rowtype; sku_id text; oid text; good integer; waste integer; sides integer; mr numeric; ir numeric; links text[]; linked_qty numeric; link_id text;
begin
 a:=kadr_private.require_actor(true); replay:=kadr_private.begin_request(p_request,a,'record_production',p); if replay is not null then return replay; end if;
 perform kadr_private.check_keys(p,array['sku','order_id','good_sheets','waste_sheets','printed_sides','material_rate','ink_rate','rate_version','evidence','note','writeoff_ids']);
 sku_id:=kadr_private.require_text(p,'sku'); oid:=kadr_private.require_text(p,'order_id');
 good:=(p->>'good_sheets')::integer; waste:=(p->>'waste_sheets')::integer; sides:=(p->>'printed_sides')::integer; mr:=(p->>'material_rate')::numeric; ir:=(p->>'ink_rate')::numeric;
 if good is null or good<0 or waste<0 or (waste is not null and good+waste<=0) or sides is null or sides<0 or (waste is not null and sides>2::bigint*(good::bigint+waste)) or mr<0 or ir<0 or mr::text in ('NaN','Infinity','-Infinity') or ir::text in ('NaN','Infinity','-Infinity') then raise exception 'invalid production quantities or rates'; end if;
 perform 1 from kadr_private.orders where id=oid and agreed_price is not null for update; if not found then raise exception 'agreed order required'; end if;
 select coalesce(array_agg(x),array[]::text[]) into links from jsonb_array_elements_text(coalesce(p->'writeoff_ids','[]'::jsonb)) x;
 perform kadr_private.lock_stock(sku_id,case when cardinality(links)=0 then good+coalesce(waste,0) else 0 end);
 if cardinality(links)>0 then
  if waste is null or cardinality(links)<>(select count(distinct x) from unnest(links) x) then raise exception 'linked writeoffs require unique IDs and known total'; end if;
  select coalesce(sum(quantity),0) into linked_qty from kadr_private.stock_writeoffs w where w.id=any(links) and w.sku=sku_id and w.order_id=oid and w.status='списано' and not exists(select 1 from kadr_private.production_writeoffs l where l.writeoff_id=w.id);
  if linked_qty<>good+waste or cardinality(links)<>(select count(*) from kadr_private.stock_writeoffs w where w.id=any(links) and w.sku=sku_id and w.order_id=oid and w.status='списано' and not exists(select 1 from kadr_private.production_writeoffs l where l.writeoff_id=w.id)) then raise exception 'writeoff links mismatch or already used'; end if;
 elsif waste is null and exists(select 1 from kadr_private.material_skus where id=sku_id and history_complete) then raise exception 'known stock requires known waste'; end if;
 insert into kadr_private.production_batches(id,order_id,sku,good_sheets,waste_sheets,printed_sides,material_rate,ink_rate,rate_version,evidence,material_mode,stock_consumption_mode,status,note)
 values(kadr_private.next_id('PR','kadr_private.production_number'::regclass),oid,sku_id,good,waste,sides,mr,ir,kadr_private.require_text(p,'rate_version'),kadr_private.require_text(p,'evidence'),case when cardinality(links)>0 then 'факт отдельно' else 'оценка' end,case when cardinality(links)>0 then 'linked_writeoff' else 'production' end,'учтено',p->>'note') returning * into v;
 foreach link_id in array links loop insert into kadr_private.production_writeoffs(production_id,writeoff_id) values(v.id,link_id); end loop;
 return kadr_private.finish_request(p_request,a,'record_production','production',v.id,null,to_jsonb(v));
end $$;
revoke all on all functions in schema kadr_private from public,anon,authenticated;
