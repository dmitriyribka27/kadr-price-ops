-- Physical count is a point-in-time checkpoint recorded during the current Tbilisi day.
-- Historical movements are left with recorded_at=NULL (cannot be guessed).
alter table kadr_private.stock_receipts add column recorded_at timestamptz;
alter table kadr_private.stock_writeoffs add column recorded_at timestamptz;
alter table kadr_private.stock_receipts alter column recorded_at set default clock_timestamp();
alter table kadr_private.stock_writeoffs alter column recorded_at set default clock_timestamp();
alter table kadr_private.production_batches alter column recorded_at set default clock_timestamp();
alter table kadr_private.inventory_counts alter column recorded_at set default clock_timestamp();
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
            inventory_counts.quantity,
            inventory_counts.recorded_at
           FROM kadr_private.inventory_counts
          WHERE inventory_counts.sku = s.id
          ORDER BY inventory_counts.counted_on DESC, inventory_counts.recorded_at DESC
         LIMIT 1) inv ON true
     CROSS JOIN LATERAL ( SELECT COALESCE(sum(stock_receipts.quantity), 0::numeric) AS qty
           FROM kadr_private.stock_receipts
          WHERE stock_receipts.sku = s.id AND stock_receipts.status = 'получено'::text AND stock_receipts.received_on >= inv.counted_on AND stock_receipts.recorded_at > inv.recorded_at) postr
     CROSS JOIN LATERAL ( SELECT COALESCE(sum(stock_writeoffs.quantity), 0::numeric) AS qty
           FROM kadr_private.stock_writeoffs
          WHERE stock_writeoffs.sku = s.id AND stock_writeoffs.status = 'списано'::text AND stock_writeoffs.effective_date >= inv.counted_on AND stock_writeoffs.recorded_at > inv.recorded_at) postw
     CROSS JOIN LATERAL ( SELECT COALESCE(sum(pc.known_sheets) FILTER (WHERE pc.stock_consumption_mode = 'production'::text), 0::bigint) AS qty,
            count(*) FILTER (WHERE pc.stock_consumption_mode = 'unresolved'::text OR pc.stock_consumption_mode = 'production'::text AND pc.total_sheets IS NULL) AS incomplete
           FROM kadr_private.production_calculations pc
             JOIN kadr_private.production_batches pb ON pb.id = pc.id
          WHERE pc.sku = s.id AND pc.status = 'учтено'::text AND pb.recorded_at > inv.recorded_at AND (pb.recorded_at AT TIME ZONE 'Asia/Tbilisi'::text)::date >= inv.counted_on) postp
     CROSS JOIN LATERAL ( SELECT
                CASE
                    WHEN inv.counted_on IS NOT NULL AND postp.incomplete = 0 THEN inv.quantity + postr.qty - postw.qty - postp.qty::numeric
                    WHEN inv.counted_on IS NULL AND s.history_complete AND p.incomplete = 0 THEN r.qty - w.qty - p.qty::numeric
                    ELSE NULL::numeric
                END AS balance) calc;;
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
 if day<>(clock_timestamp() at time zone 'Asia/Tbilisi')::date
 then raise exception 'count must be recorded on the day of physical inventory';end if;
 perform 1 from kadr_private.material_skus where id=sku_id for update;
 if not found then raise exception 'unknown stock SKU';end if;
 if exists(select 1 from kadr_private.inventory_counts where sku=sku_id and counted_on>=day)
 then raise exception 'inventory date must follow previous count';end if;
 insert into kadr_private.inventory_counts(sku,counted_on,quantity,evidence)
 values(sku_id,day,qty,evidence_text) returning * into v;
 return kadr_private.finish_request(p_request,actor,'record_inventory_count','inventory',v.id::text,null,to_jsonb(v));
end $function$
;
revoke all on function kadr_private.record_inventory_count(uuid,jsonb) from public,anon,authenticated;
