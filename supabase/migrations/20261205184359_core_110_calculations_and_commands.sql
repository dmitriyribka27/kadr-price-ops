
create sequence kadr_private.payment_number;
create sequence kadr_private.expense_number;
create sequence kadr_private.production_number;
create sequence kadr_private.writeoff_number;
create sequence kadr_private.receipt_number;
create sequence kadr_private.design_number;
create table kadr_private.core_state (
 singleton boolean primary key default true check(singleton),
 writes_enabled boolean not null default false
);
insert into kadr_private.core_state(singleton) values(true);
alter table kadr_private.core_state enable row level security;
revoke all on kadr_private.core_state from public,anon,authenticated;
create function kadr_private.reject_mutation() returns trigger language plpgsql set search_path='' as $$
begin raise exception 'append-only record' using errcode='55000'; end $$;
create trigger payment_immutable before update or delete on kadr_private.payments for each row execute function kadr_private.reject_mutation();
create trigger audit_immutable before update or delete on kadr_private.audit_log for each row execute function kadr_private.reject_mutation();
create view kadr_private.payment_allocations with (security_invoker=true) as
select p.id,p.order_id,p.effective_date,
 s.sign*p.amount as received, s.sign*p.tips as tips,
 s.sign*(p.amount-p.tips) as order_payment,
 s.sign*round(p.amount*0.25,2) as bella,
 s.sign*round(p.amount*0.30,2) as turnover,
 s.sign*round(p.amount*0.15,2) as december,
 s.sign*round(p.amount*0.15,2) as holidays,
 s.sign*(p.amount-round(p.amount*0.25,2)-round(p.amount*0.30,2)-2*round(p.amount*0.15,2)) as dima
from kadr_private.payments p cross join lateral (select case when p.reverses_id is null then 1 else -1 end as sign) s;
create view kadr_private.production_calculations with (security_invoker=true) as
select p.*,
 case when good_sheets is not null and waste_sheets is not null then good_sheets+waste_sheets end as total_sheets,
 coalesce(good_sheets,0)+coalesce(waste_sheets,0) as known_sheets,
 case when good_sheets is not null and waste_sheets is not null then (good_sheets+waste_sheets)*material_rate end as material_cost,
 printed_sides*ink_rate as ink_cost,
 case when material_mode='факт отдельно' then 0 when good_sheets is not null and waste_sheets is not null then (good_sheets+waste_sheets)*material_rate end as material_accounted,
 waste_sheets::numeric/nullif(good_sheets+waste_sheets,0) as waste_ratio
from kadr_private.production_batches p;
create view kadr_private.order_financials with (security_invoker=true) as
select o.id,o.agreed_price,
 pay.received,pay.tips,pay.order_payment,
 case when o.agreed_price is not null then greatest(0,o.agreed_price-pay.order_payment) end as debt,
 case when o.agreed_price is null then 'не согласовано' when pay.order_payment>o.agreed_price then 'переплата' when pay.order_payment=o.agreed_price then 'оплачено' when pay.order_payment>0 then 'частично' else 'не оплачено' end as payment_status,
 case when wr.incomplete=0 then exp.cost+wr.cost end as direct_cost,
 pr.material_cost,pr.ink_cost,
 case when o.estimate_complete and wr.incomplete=0 and pr.material_cost is not null and pr.ink_cost is not null then round(exp.cost+wr.cost+pr.material_cost+pr.ink_cost,2) end as estimated_cost,
 case when o.estimate_complete and wr.incomplete=0 and pr.material_cost is not null and pr.ink_cost is not null then o.agreed_price-round(exp.cost+wr.cost+pr.material_cost+pr.ink_cost,2) end as estimated_profit,
 case when o.actual_cost_complete and wr.incomplete=0 and pr.ink_cost is not null then round(o.agreed_price-exp.cost-wr.cost-pr.ink_cost,2) end as actual_profit
from kadr_private.orders o
cross join lateral (select coalesce(sum(received),0) received,coalesce(sum(tips),0) tips,coalesce(sum(order_payment),0) order_payment from kadr_private.payment_allocations where order_id=o.id) pay
cross join lateral (select coalesce(sum(amount),0) cost from kadr_private.expenses where order_id=o.id and fact_type='факт' and accounting_kind='прямой расход') exp
cross join lateral (select coalesce(sum(quantity*unit_rate),0) cost,count(*) filter(where unit_rate is null) incomplete from kadr_private.stock_writeoffs where order_id=o.id and status='списано') wr
cross join lateral (select case when count(*)>0 and count(*)=count(material_accounted) then sum(material_accounted) end material_cost,case when count(*)>0 and count(*)=count(ink_cost) then sum(ink_cost) end ink_cost from kadr_private.production_calculations where order_id=o.id and status='учтено') pr;
create view kadr_private.stock_balances with (security_invoker=true) as
select s.id,s.name,s.unit,s.history_complete,
 r.qty as received,w.qty as written_off,p.qty as production_known,
 case when s.history_complete and p.incomplete=0 then r.qty-w.qty-p.qty end as balance,
 case when not s.history_complete or p.incomplete>0 then 'инвентаризация' when r.qty-w.qty-p.qty<0 then 'отрицательный остаток' else 'OK' end as control
from kadr_private.material_skus s
cross join lateral(select coalesce(sum(quantity),0) qty from kadr_private.stock_receipts where sku=s.id and status='получено') r
cross join lateral(select coalesce(sum(quantity),0) qty from kadr_private.stock_writeoffs where sku=s.id and status='списано') w
cross join lateral(select coalesce(sum(known_sheets) filter(where stock_consumption_mode='production'),0) qty,count(*) filter(where stock_consumption_mode='unresolved' or (stock_consumption_mode='production' and total_sheets is null)) incomplete from kadr_private.production_calculations where sku=s.id and status='учтено') p;
create function kadr_private.require_actor(p_write boolean) returns uuid language plpgsql set search_path='' as $$
declare a uuid:=auth.uid(); r text;
begin
 select role into r from kadr_private.app_users where auth_id=a and active for share;
 if not found or a is null or (p_write and r not in ('admin','operator')) then raise exception 'access denied' using errcode='42501'; end if;
 if p_write and not exists(select 1 from kadr_private.core_state where singleton and writes_enabled) then raise exception 'cutover not enabled' using errcode='55000'; end if;
 return a;
end $$;
create function kadr_private.begin_request(p_id uuid,p_actor uuid,p_operation text,p_payload jsonb) returns jsonb language plpgsql set search_path='' as $$
declare old kadr_private.operation_requests%rowtype;
begin
 if p_id is null or p_payload is null or jsonb_typeof(p_payload)<>'object' then raise exception 'invalid request' using errcode='22023'; end if;
 insert into kadr_private.operation_requests(request_id,actor_id,operation,payload) values(p_id,p_actor,p_operation,p_payload) on conflict(request_id) do nothing;
 select * into strict old from kadr_private.operation_requests where request_id=p_id for update;
 if old.actor_id<>p_actor or old.operation<>p_operation or old.payload<>p_payload then raise exception 'request key conflict' using errcode='23505'; end if;
 return old.result;
end $$;
create function kadr_private.finish_request(p_id uuid,p_actor uuid,p_operation text,p_entity text,p_entity_id text,p_before jsonb,p_after jsonb) returns jsonb language plpgsql set search_path='' as $$
begin
 insert into kadr_private.audit_log(actor_id,operation,entity_type,entity_id,before_value,after_value,request_id) values(p_actor,p_operation,p_entity,p_entity_id,p_before,p_after,p_id);
 update kadr_private.operation_requests set result=p_after where request_id=p_id and result is null;
 if not found then raise exception 'request already completed'; end if;
 return p_after;
end $$;
create function kadr_private.next_id(p_prefix text,p_sequence regclass) returns text language sql volatile set search_path='' as $$
 select p_prefix||'-'||lpad(n::text,greatest(4,length(n::text)),'0') from (select nextval(p_sequence) n) q
$$;
create function kadr_private.money(p_value jsonb) returns numeric language plpgsql immutable set search_path='' as $$
declare n numeric;
begin
 if p_value is null or jsonb_typeof(p_value)='null' then return null; end if;
 if jsonb_typeof(p_value)<>'number' then raise exception 'money must be numeric'; end if;
 n:=(p_value::text)::numeric;
 if n<0 or n<>round(n,2) or n>=1000000000000 then raise exception 'invalid money'; end if;
 return n;
end $$;
create function kadr_private.create_order(p_request uuid,p jsonb) returns jsonb language plpgsql set search_path='' as $$
declare a uuid; replay jsonb; o kadr_private.orders%rowtype; c uuid;
begin
 a:=kadr_private.require_actor(true); replay:=kadr_private.begin_request(p_request,a,'create_order',p); if replay is not null then return replay; end if;
 if exists(select 1 from jsonb_object_keys(p) k where k not in ('client_id','product','parameters','proposed_price','next_action','assignee')) then raise exception 'unknown field'; end if;
 c:=(p->>'client_id')::uuid;
 if c is null or not exists(select 1 from kadr_private.clients where id=c) or nullif(btrim(p->>'product'),'') is null then raise exception 'client and product required'; end if;
 insert into kadr_private.orders(id,client_id,created_at,status,product,parameters,proposed_price,next_action,assignee)
 values(kadr_private.next_id('K','kadr_private.order_number'::regclass),c,now(),'Новая',p->>'product',p->>'parameters',kadr_private.money(p->'proposed_price'),p->>'next_action',p->>'assignee') returning * into o;
 return kadr_private.finish_request(p_request,a,'create_order','order',o.id,null,to_jsonb(o));
end $$;
create function kadr_private.update_order(p_request uuid,p jsonb) returns jsonb language plpgsql set search_path='' as $$
declare a uuid; replay jsonb; old kadr_private.orders%rowtype; o kadr_private.orders%rowtype;
begin
 a:=kadr_private.require_actor(true); replay:=kadr_private.begin_request(p_request,a,'update_order',p); if replay is not null then return replay; end if;
 if exists(select 1 from jsonb_object_keys(p) k where k not in ('id','expected_revision','parameters','next_action','next_action_at','delivery_at','production_deadline','assignee','proposed_price')) then raise exception 'unknown or protected field'; end if;
 select * into strict old from kadr_private.orders where id=p->>'id' for update;
 if old.revision is distinct from (p->>'expected_revision')::bigint then raise exception 'revision conflict' using errcode='40001'; end if;
 update kadr_private.orders set revision=revision+1,updated_at=now(),
 parameters=case when p?'parameters' then p->>'parameters' else old.parameters end,
 next_action=case when p?'next_action' then p->>'next_action' else old.next_action end,
 next_action_at=case when p?'next_action_at' then (p->>'next_action_at')::timestamptz else old.next_action_at end,
 delivery_at=case when p?'delivery_at' then (p->>'delivery_at')::timestamptz else old.delivery_at end,
 production_deadline=case when p?'production_deadline' then (p->>'production_deadline')::timestamptz else old.production_deadline end,
 assignee=case when p?'assignee' then p->>'assignee' else old.assignee end,
 proposed_price=case when p?'proposed_price' then kadr_private.money(p->'proposed_price') else old.proposed_price end
 where id=old.id returning * into o;
 return kadr_private.finish_request(p_request,a,'update_order','order',o.id,to_jsonb(old),to_jsonb(o));
end $$;
create function kadr_private.record_payment(p_request uuid,p jsonb) returns jsonb language plpgsql set search_path='' as $$
declare a uuid; replay jsonb; o kadr_private.orders%rowtype; v kadr_private.payments%rowtype; amt numeric; paid numeric; tip numeric;
begin
 a:=kadr_private.require_actor(true); replay:=kadr_private.begin_request(p_request,a,'record_payment',p); if replay is not null then return replay; end if;
 if exists(select 1 from jsonb_object_keys(p) k where k not in ('order_id','amount','effective_date','method','evidence','external_id','note')) then raise exception 'unknown field'; end if;
 amt:=kadr_private.money(p->'amount');
 if amt is null or amt<=0 or nullif(btrim(p->>'evidence'),'') is null or p->>'effective_date' is null then raise exception 'amount, date and evidence required'; end if;
 select * into strict o from kadr_private.orders where id=p->>'order_id' for update;
 if o.agreed_price is null then raise exception 'agreed price required for allocation'; end if;
 select order_payment into strict paid from kadr_private.order_financials where id=o.id;
 tip:=greatest(0,amt-greatest(0,o.agreed_price-paid));
 insert into kadr_private.payments(id,order_id,effective_date,amount,tips,method,payment_type,evidence,note,external_id,request_key)
 values(kadr_private.next_id('PAY','kadr_private.payment_number'::regclass),o.id,(p->>'effective_date')::date,amt,tip,coalesce(nullif(p->>'method',''),'TBC, перевод'),case when tip>0 then 'оплата + чаевые' when paid+amt>=o.agreed_price then 'полная оплата' else 'частичная оплата' end,p->>'evidence',p->>'note',nullif(p->>'external_id',''),p_request::text) returning * into v;
 return kadr_private.finish_request(p_request,a,'record_payment','payment',v.id,null,to_jsonb(v));
end $$;
revoke all on all functions in schema kadr_private from public,anon,authenticated;
revoke all on all tables in schema kadr_private from public,anon,authenticated;
revoke all on all sequences in schema kadr_private from public,anon,authenticated;
