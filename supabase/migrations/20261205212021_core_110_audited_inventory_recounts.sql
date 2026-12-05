-- Allow an append-only, explicitly justified physical recount on the same day.
drop index kadr_private.inventory_one_count_per_sku_day;
alter table kadr_private.inventory_counts add column reason text;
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
 perform kadr_private.check_keys(p,array['sku','counted_on','quantity','evidence','reason']);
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
 if exists(select 1 from kadr_private.inventory_counts where sku=sku_id and counted_on=day)
 then perform kadr_private.require_text(p,'reason');end if;
 insert into kadr_private.inventory_counts(sku,counted_on,quantity,evidence,reason)
 values(sku_id,day,qty,evidence_text,nullif(btrim(p->>'reason'),'')) returning * into v;
 return kadr_private.finish_request(p_request,actor,'record_inventory_count','inventory',v.id::text,null,to_jsonb(v));
end $function$
;
revoke all on function kadr_private.record_inventory_count(uuid,jsonb) from public,anon,authenticated;
