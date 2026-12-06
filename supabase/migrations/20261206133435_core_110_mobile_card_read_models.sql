
CREATE OR REPLACE VIEW kadr_private.crm_order_cards AS
 SELECT o.id,o.status,o.revision,o.created_at,o.updated_at,o.product,o.parameters,
 o.quantity,o.quantity_unit,o.assignee,o.next_action,o.next_action_at,o.production_deadline,o.delivery_at,
 o.client_id,c.name AS client_name,c.contact AS client_contact,c.channel AS client_channel,
 o.agreed_price AS agreed_amount, f.received AS received_amount,f.order_payment,f.tips,
 f.debt AS outstanding_amount,f.payment_status,f.actual_profit AS verified_profit,
 f.estimated_profit,o.actual_cost_complete,
 (SELECT count(*)::integer FROM kadr_private.order_items i WHERE i.order_id=o.id) AS line_count,
 (SELECT count(*)::integer FROM kadr_private.crm_tasks t WHERE t.order_id=o.id
  AND t.status NOT IN ('выполнена','отменена')) AS open_tasks,
 (SELECT jsonb_build_object('id',d.id,'title',d.title,'status',d.status,
   'deadline',d.deadline,'revision',d.revision)
 FROM kadr_private.design_tasks d WHERE d.order_id=o.id ORDER BY d.id DESC LIMIT 1) AS design_summary
 FROM kadr_private.orders o
 LEFT JOIN kadr_private.clients c ON c.id=o.client_id
 LEFT JOIN kadr_private.order_profit_verified f ON f.id=o.id;
CREATE OR REPLACE VIEW kadr_private.crm_client_cards AS
 SELECT c.id,c.name,c.contact,c.channel,c.additional_contacts,c.created_at,
 (SELECT count(*)::integer FROM kadr_private.orders o WHERE o.client_id=c.id) AS orders_count,
 (SELECT count(*)::integer FROM kadr_private.crm_tasks t
  WHERE t.client_id=c.id AND t.status NOT IN ('выполнена','отменена')) AS open_tasks,
 (SELECT max(t.due_at) FROM kadr_private.crm_tasks t WHERE t.client_id=c.id
  AND t.status NOT IN ('выполнена','отменена')) AS latest_task_due_at,
 (SELECT max(a.happened_at) FROM kadr_private.client_activities a WHERE a.client_id=c.id) AS last_contact_at
 FROM kadr_private.clients c;
CREATE OR REPLACE VIEW kadr_private.crm_today_actions AS
 SELECT e.id,e.source_id,e.entity,e.kind,e.title,e.due_at,e.status,e.assignee,
 (e.due_at < clock_timestamp()) AS overdue
 FROM kadr_private.calendar_events e
 WHERE e.due_at IS NOT NULL
 AND e.status NOT IN ('Выдана','Закрыта без заказа','Завершено','выполнена','отменена');

CREATE OR REPLACE FUNCTION public.kadr_read(resource text, after_id text DEFAULT NULL::text, page_size integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare result jsonb;
begin
 perform kadr_private.require_session(false);
 if page_size is null or page_size<1 or page_size>200 then raise exception 'invalid page size' using errcode='22023'; end if;
 case resource
 when 'orders' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.orders where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'clients' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.clients where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'financials' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.order_profit_verified where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'payments' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.payment_allocations where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'expenses' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.expenses where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'stock' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.stock_balances where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'production' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.production_calculations where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'design' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.design_tasks where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'catalog' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.catalog_skus where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'materials' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.material_packages where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'decisions' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.decisions where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'content' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.content_records where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'receipts' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.stock_receipts where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'writeoffs' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.stock_writeoffs where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'inventory' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.inventory_counts where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'calendar' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.calendar_events where after_id is null or id::text>after_id order by id::text limit page_size) q;

 when 'order_cards' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.crm_order_cards where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'client_cards' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.crm_client_cards where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'today_actions' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.crm_today_actions where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'order_items' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.order_items where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'tasks' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.crm_tasks where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'activities' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.client_activities where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'content_metrics' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.content_metrics where after_id is null or id::text>after_id order by id::text limit page_size) q;
 else raise exception 'unknown resource' using errcode='22023';
 end case;
 return result;
end $function$
;
