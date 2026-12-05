
-- Reject special numeric values at the storage boundary, including owner/import writes.
alter table kadr_private.stock_receipts add constraint receipt_qty_finite check(quantity>0 and quantity<'Infinity'::numeric);
alter table kadr_private.stock_writeoffs add constraint writeoff_qty_finite check(quantity>0 and quantity<'Infinity'::numeric);
alter table kadr_private.stock_writeoffs add constraint writeoff_rate_finite check(unit_rate is null or (unit_rate>=0 and unit_rate<'Infinity'::numeric));
alter table kadr_private.production_batches add constraint production_rates_finite check((material_rate is null or material_rate<'Infinity'::numeric) and (ink_rate is null or ink_rate<'Infinity'::numeric));
alter table kadr_private.production_batches add constraint production_sides_bound check(good_sheets is null or waste_sheets is null or printed_sides is null or printed_sides<=2::bigint*(good_sheets::bigint+waste_sheets::bigint));
alter table kadr_private.payments add constraint payment_finite check(amount<'Infinity'::numeric and tips<'Infinity'::numeric);
alter table kadr_private.expenses add constraint expense_finite check(amount<'Infinity'::numeric);
alter table kadr_private.orders add constraint order_amount_finite check((agreed_price is null or agreed_price<'Infinity'::numeric) and (proposed_price is null or proposed_price<'Infinity'::numeric));
create function kadr_private.validate_payment_insert() returns trigger language plpgsql set search_path='' as $$
declare original kadr_private.payments%rowtype;
begin
 perform 1 from kadr_private.orders where id=new.order_id for update;
 if new.reverses_id is not null then
  select * into strict original from kadr_private.payments where id=new.reverses_id;
  if original.reverses_id is not null or original.order_id<>new.order_id or original.amount<>new.amount or original.tips<>new.tips then raise exception 'invalid reversal'; end if;
 end if;
 return new;
end $$;
create trigger payment_insert_guard before insert on kadr_private.payments for each row execute function kadr_private.validate_payment_insert();
create function kadr_private.invalidate_order_financials() returns trigger language plpgsql set search_path='' as $$
begin
 if new.order_id is not null then
 update kadr_private.orders set revision=revision+1,updated_at=now(),
 actual_cost_complete=case when tg_table_name='payments' then actual_cost_complete else false end,
 estimate_complete=case when tg_table_name='payments' then estimate_complete else false end where id=new.order_id;
 end if;
 return new;
end $$;
create trigger payment_order_revision after insert on kadr_private.payments for each row execute function kadr_private.invalidate_order_financials();
create trigger expense_order_revision after insert on kadr_private.expenses for each row execute function kadr_private.invalidate_order_financials();
create trigger production_order_revision after insert on kadr_private.production_batches for each row execute function kadr_private.invalidate_order_financials();
create trigger writeoff_order_revision after insert on kadr_private.stock_writeoffs for each row execute function kadr_private.invalidate_order_financials();
create function kadr_private.amend_order_price(p_request uuid,p jsonb) returns jsonb language plpgsql set search_path='' as $$
declare a uuid; replay jsonb; old kadr_private.orders%rowtype; o kadr_private.orders%rowtype; amt numeric; paid numeric;
begin
 a:=kadr_private.require_actor(true); replay:=kadr_private.begin_request(p_request,a,'amend_order_price',p); if replay is not null then return replay; end if;
 perform kadr_private.check_keys(p,array['id','expected_revision','agreed_price','evidence']);
 if not exists(select 1 from kadr_private.app_users where auth_id=a and role='admin') then raise exception 'admin required' using errcode='42501'; end if;
 old:=kadr_private.lock_order(p); amt:=kadr_private.money(p->'agreed_price'); perform kadr_private.require_text(p,'evidence');
 select order_payment into strict paid from kadr_private.order_financials where id=old.id;
 if old.agreed_price is null or amt is null or amt=old.agreed_price or amt<paid or old.status in ('Выдана','Закрыта без заказа') then raise exception 'amendment requires review or separate correction'; end if;
 update kadr_private.orders set agreed_price=amt,revision=revision+1,updated_at=now(),status=case when status='Оплачена' and paid<amt then 'Согласована' else status end where id=old.id returning * into o;
 return kadr_private.finish_request(p_request,a,'amend_order_price','order',o.id,to_jsonb(old),to_jsonb(o));
end $$;
-- Do not certify reported profit unless material accounting and ink are complete.
create view kadr_private.order_profit_verified with (security_invoker=true) as
select f.id,f.agreed_price,f.received,f.tips,f.order_payment,f.debt,f.payment_status,f.direct_cost,f.material_cost,f.ink_cost,f.estimated_cost,f.estimated_profit,
 case when o.actual_cost_complete and f.direct_cost is not null and f.ink_cost is not null and exists(select 1 from kadr_private.production_batches p where p.order_id=o.id and p.status='учтено') and not exists(
 select 1 from kadr_private.production_calculations p where p.order_id=o.id and p.status='учтено' and (p.ink_cost is null or p.material_mode<>'факт отдельно' or not(
 exists(select 1 from kadr_private.production_writeoffs l where l.production_id=p.id) or exists(select 1 from kadr_private.production_expenses l join kadr_private.expenses e on e.id=l.expense_id where l.production_id=p.id and e.fact_type='факт' and e.accounting_kind='прямой расход' and e.order_id=o.id))))
 then f.actual_profit end as actual_profit
from kadr_private.order_financials f join kadr_private.orders o on o.id=f.id;
revoke all on all functions in schema kadr_private from public,anon,authenticated;
revoke all on all tables in schema kadr_private from public,anon,authenticated;
