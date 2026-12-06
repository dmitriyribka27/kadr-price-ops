-- Stable, read-only, owner-admin finance source for a future daily automation.
-- Deliberately independent of Google Sheets; unavailable to anon and operators.
CREATE OR REPLACE FUNCTION public.kadr_finance_report(p_from date, p_to date)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE a uuid; res jsonb;
BEGIN
 a:=kadr_private.require_session(false);
 IF NOT EXISTS (SELECT 1 FROM kadr_private.app_users WHERE auth_id=a AND active AND role='admin')
 THEN RAISE EXCEPTION 'admin required' USING errcode='42501'; END IF;
 IF p_from IS NULL OR p_to IS NULL OR p_from>p_to OR p_to-p_from>366
 THEN RAISE EXCEPTION 'invalid reporting period' USING errcode='22023'; END IF;
 WITH payment_period AS (
  SELECT coalesce(sum(received),0)::numeric(12,2) received,
    coalesce(sum(order_payment),0)::numeric(12,2) order_payment,
    coalesce(sum(tips),0)::numeric(12,2) tips,
    count(*) FILTER (WHERE received>0) positive_events,
    count(*) FILTER (WHERE received<0) reversals
  FROM kadr_private.payment_allocations WHERE effective_date BETWEEN p_from AND p_to
 ), expense_period AS (
  SELECT
    coalesce(sum(amount) FILTER (WHERE fact_type='факт' AND money_movement='оплачено'),0)::numeric(12,2) paid_expenses,
    coalesce(sum(amount) FILTER (WHERE fact_type='факт' AND money_movement='оплачено' AND accounting_kind='закупка / инструмент'),0)::numeric(12,2) purchases,
    coalesce(sum(amount) FILTER (WHERE fact_type='факт' AND accounting_kind='прямой расход'),0)::numeric(12,2) direct_cost_recorded,
    coalesce(sum(amount) FILTER (WHERE fact_type='оценка'),0)::numeric(12,2) estimates,
    count(*) FILTER (WHERE fact_type='оценка') estimates_count
  FROM kadr_private.expenses WHERE effective_date BETWEEN p_from AND p_to
 ), finance_orders AS (
  SELECT f.*,o.status,o.next_action,o.delivery_at,o.production_deadline,o.actual_cost_complete
  FROM kadr_private.order_profit_verified f JOIN kadr_private.orders o ON o.id=f.id
 ), due AS (
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id',id,'status',status,'agreed',agreed_price,'paid',order_payment,'remaining',debt,
    'next_action',next_action,'delivery_at',delivery_at,'production_deadline',production_deadline)
    ORDER BY id),'[]'::jsonb) items
  FROM finance_orders WHERE debt>0
 ), profitability AS (
  SELECT count(*) FILTER (WHERE agreed_price IS NOT NULL) agreed_orders,
     count(*) FILTER (WHERE actual_profit IS NOT NULL) verified_orders,
     coalesce(sum(actual_profit),0)::numeric(12,2) verified_subset_profit,
     count(*) FILTER (WHERE actual_profit IS NULL AND agreed_price IS NOT NULL) without_verified_profit
  FROM finance_orders
 ), deadlines AS (
  SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'status',status,'next_action',next_action,
    'delivery_at',delivery_at,'production_deadline',production_deadline) ORDER BY id),'[]'::jsonb) items
  FROM finance_orders
  WHERE (delivery_at::date BETWEEN p_from AND p_to)
    OR (production_deadline::date BETWEEN p_from AND p_to)
 ), status_conflicts AS (
  SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'status',status,'payment_status',payment_status)),'[]'::jsonb) items
  FROM finance_orders WHERE (status='Оплачена' AND payment_status NOT IN ('оплачено','переплата'))
 )
 SELECT jsonb_build_object('source','Supabase CORE','authoritative', (SELECT writes_enabled FROM kadr_private.core_state),
  'period_from',p_from,'period_to',p_to,'generated_at',clock_timestamp(),
  'payments',to_jsonb(payment_period),'expenses',to_jsonb(expense_period),
  'orders',jsonb_build_object('agreed_total',(SELECT coalesce(sum(agreed_price),0) FROM finance_orders),
    'net_received_total',(SELECT coalesce(sum(received),0) FROM finance_orders),
    'outstanding_total',(SELECT coalesce(sum(debt),0) FROM finance_orders),
    'outstanding',due.items),
  'profit_coverage',to_jsonb(profitability),'upcoming_or_due',deadlines.items,
  'payment_status_conflicts',status_conflicts.items,
  'caveats',jsonb_build_array('received is not profit','purchases are not automatically consumed costs',
    'unverified profit is null and excluded from subtotal','internal payment allocation is not an expense',
    'Google remains authoritative while writes_enabled=false'))
 INTO res
 FROM payment_period,expense_period,due,profitability,deadlines,status_conflicts;
 RETURN res;
END $function$;
REVOKE ALL ON FUNCTION public.kadr_finance_report(date,date) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.kadr_finance_report(date,date) TO authenticated;
