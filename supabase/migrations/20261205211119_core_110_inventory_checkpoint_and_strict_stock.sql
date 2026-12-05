-- CORE 1.1.0: physical inventory count as audited end-of-day checkpoint.
-- Historical production events remain with recorded_at=NULL; no invented timestamps.
alter table kadr_private.inventory_counts alter column counted_on set not null, alter column quantity set not null, alter column evidence set not null;
alter table kadr_private.inventory_counts add constraint inventory_quantity_finite check (quantity>=0 and quantity<'Infinity'::numeric and quantity<1000000000000);
alter table kadr_private.inventory_counts add constraint inventory_evidence_present check (nullif(btrim(evidence),'') is not null);
create unique index inventory_one_count_per_sku_day on kadr_private.inventory_counts(sku,counted_on);
create trigger inventory_immutable before update or delete on kadr_private.inventory_counts for each row execute function kadr_private.reject_mutation();
alter table kadr_private.production_batches add column recorded_at timestamptz;
alter table kadr_private.production_batches alter column recorded_at set default now();
create or replace view kadr_private.stock_balances with (security_invoker=true) as
 SELECT s.id,
    s.name,
    s.unit,
    s.history_complete,
    r.qty AS received,
    w.qty AS written_off,
    p.qty AS production_known,
    calc.balance,
        CASE
            WHEN inv.counted_on IS NOT NULL AND postp.incomplete > 0 THEN 'инвентаризация'::text
            WHEN inv.counted_on IS NULL AND (NOT s.history_complete OR p.incomplete > 0) THEN 'инвентаризация'::text
            WHEN calc.balance IS NULL THEN 'инвентаризация'::text
            WHEN calc.balance < 0::numeric THEN 'отрицательный остаток'::text
            ELSE 'OK'::text
        END AS control,
    inv.counted_on,
    inv.quantity AS counted_quantity
   FROM kadr_private.material_skus s
     CROSS JOIN LATERAL ( SELECT COALESCE(sum(stock_receipts.quantity), 0::numeric) AS qty
           FROM kadr_private.stock_receipts
          WHERE stock_receipts.sku = s.id AND stock_receipts.status = 'получено'::text) r
     CROSS JOIN LATERAL ( SELECT COALESCE(sum(stock_writeoffs.quantity), 0::numeric) AS qty
           FROM kadr_private.stock_writeoffs
          WHERE stock_writeoffs.sku = s.id AND stock_writeoffs.status = 'списано'::text) w
     CROSS JOIN LATERAL ( SELECT COALESCE(sum(production_calculations.known_sheets) FILTER (WHERE production_calculations.stock_consumption_mode = 'production'::text), 0::bigint) AS qty,
            count(*) FILTER (WHERE production_calculations.stock_consumption_mode = 'unresolved'::text OR production_calculations.stock_consumption_mode = 'production'::text AND production_calculations.total_sheets IS NULL) AS incomplete
           FROM kadr_private.production_calculations
          WHERE production_calculations.sku = s.id AND production_calculations.status = 'учтено'::text) p
     LEFT JOIN LATERAL ( SELECT inventory_counts.counted_on,
            inventory_counts.quantity
           FROM kadr_private.inventory_counts
          WHERE inventory_counts.sku = s.id
          ORDER BY inventory_counts.counted_on DESC, inventory_counts.recorded_at DESC
         LIMIT 1) inv ON true
     CROSS JOIN LATERAL ( SELECT COALESCE(sum(stock_receipts.quantity), 0::numeric) AS qty
           FROM kadr_private.stock_receipts
          WHERE stock_receipts.sku = s.id AND stock_receipts.status = 'получено'::text AND stock_receipts.received_on > inv.counted_on) postr
     CROSS JOIN LATERAL ( SELECT COALESCE(sum(stock_writeoffs.quantity), 0::numeric) AS qty
           FROM kadr_private.stock_writeoffs
          WHERE stock_writeoffs.sku = s.id AND stock_writeoffs.status = 'списано'::text AND stock_writeoffs.effective_date > inv.counted_on) postw
     CROSS JOIN LATERAL ( SELECT COALESCE(sum(pc.known_sheets) FILTER (WHERE pc.stock_consumption_mode = 'production'::text), 0::bigint) AS qty,
            count(*) FILTER (WHERE pc.stock_consumption_mode = 'unresolved'::text OR pc.stock_consumption_mode = 'production'::text AND pc.total_sheets IS NULL) AS incomplete
           FROM kadr_private.production_calculations pc
             JOIN kadr_private.production_batches pb ON pb.id = pc.id
          WHERE pc.sku = s.id AND pc.status = 'учтено'::text AND (pb.recorded_at AT TIME ZONE 'Asia/Tbilisi'::text)::date > inv.counted_on) postp
     CROSS JOIN LATERAL ( SELECT
                CASE
                    WHEN inv.counted_on IS NOT NULL AND postp.incomplete = 0 THEN inv.quantity + postr.qty - postw.qty - postp.qty::numeric
                    WHEN inv.counted_on IS NULL AND s.history_complete AND p.incomplete = 0 THEN r.qty - w.qty - p.qty::numeric
                    ELSE NULL::numeric
                END AS balance) calc;;
CREATE OR REPLACE FUNCTION kadr_private.lock_stock(p_sku text, p_consumption numeric)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare b record;
begin
 perform 1 from kadr_private.material_skus where id=p_sku for update;
 if not found then raise exception 'unknown stock SKU';end if;
 select * into strict b from kadr_private.stock_balances where id=p_sku;
 if p_consumption>0 and (b.balance is null or b.control<>'OK' or b.balance<p_consumption)
 then raise exception 'stock balance unverified or insufficient';end if;
end $function$
;
CREATE OR REPLACE FUNCTION kadr_private.record_inventory_count(p_request uuid, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare actor uuid; replay jsonb; sku_id text; day date; qty numeric; evidence_text text;
v kadr_private.inventory_counts%rowtype;
begin
 actor:=kadr_private.require_actor(true);
 replay:=kadr_private.begin_request(p_request,actor,'record_inventory_count',p);
 if replay is not null then return replay;end if;
 perform kadr_private.check_keys(p,array['sku','counted_on','quantity','evidence']);
 if not exists(select 1 from kadr_private.app_users where auth_id=actor and active and role='admin')
 then raise exception 'inventory approval requires admin' using errcode='42501';end if;
 sku_id:=kadr_private.require_text(p,'sku');
 day:=kadr_private.require_text(p,'counted_on')::date;
 evidence_text:=kadr_private.require_text(p,'evidence');
 if jsonb_typeof(p->'quantity') is distinct from 'number' then raise exception 'inventory quantity must be numeric' using errcode='22023';end if;
 qty:=(p->>'quantity')::numeric;
 if qty<0 or qty>1000000000 or qty='Infinity'::numeric or qty='NaN'::numeric
 then raise exception 'invalid inventory quantity' using errcode='22023';end if;
 if day>(now() at time zone 'Asia/Tbilisi')::date
 then raise exception 'cannot count stock on a future date';end if;
 perform 1 from kadr_private.material_skus where id=sku_id for update;
 if not found then raise exception 'unknown stock SKU';end if;
 if exists(select 1 from kadr_private.inventory_counts where sku=sku_id and counted_on>=day)
 then raise exception 'inventory date must follow previous count';end if;
 insert into kadr_private.inventory_counts(sku,counted_on,quantity,evidence)
 values(sku_id,day,qty,evidence_text) returning * into v;
 return kadr_private.finish_request(p_request,actor,'record_inventory_count','inventory',v.id::text,null,to_jsonb(v));
end $function$
;
revoke all on all functions in schema kadr_private from public,anon,authenticated;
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
 else raise exception 'unknown resource' using errcode='22023';
 end case;
 return result;
end $function$
;
CREATE OR REPLACE FUNCTION public.kadr_command(operation text, request_id uuid, payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 perform kadr_private.require_session(true);
 if request_id is null or jsonb_typeof(payload) is distinct from 'object' or pg_column_size(payload)>65536 then raise exception 'invalid command payload' using errcode='22023'; end if;
 case operation
 when 'create_client' then return kadr_private.create_client(request_id,payload);
 when 'create_order' then return kadr_private.create_order(request_id,payload);
 when 'update_order' then return kadr_private.update_order(request_id,payload);
 when 'agree_order_price' then return kadr_private.agree_order_price(request_id,payload);
 when 'amend_order_price' then return kadr_private.amend_order_price(request_id,payload);
 when 'change_order_status' then return kadr_private.change_order_status(request_id,payload);
 when 'record_payment' then return kadr_private.record_payment(request_id,payload);
 when 'reverse_payment' then return kadr_private.reverse_payment(request_id,payload);
 when 'record_expense' then return kadr_private.record_expense(request_id,payload);
 when 'record_receipt' then return kadr_private.record_receipt(request_id,payload);
 when 'record_writeoff' then return kadr_private.record_writeoff(request_id,payload);
 when 'record_production' then return kadr_private.record_production(request_id,payload);
 when 'record_inventory_count' then return kadr_private.record_inventory_count(request_id,payload);
 else raise exception 'unknown operation' using errcode='22023';
 end case;
end $function$
;
revoke all on function public.kadr_read(text,text,integer) from public,anon,authenticated;
revoke all on function public.kadr_command(text,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.kadr_read(text,text,integer),public.kadr_command(text,uuid,jsonb) to authenticated;
