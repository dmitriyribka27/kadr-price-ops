-- CORE 1.1.0: read-only RPC smoke using existing confirmed admin session.
-- No secrets/PII, no history writes. Run manually from Supabase SQL editor or connector.
do $$
declare actor uuid; sid uuid; resource text; data jsonb; quote jsonb; allow integer := 0;
begin
 if has_function_privilege('anon','public.kadr_quote(text,integer,date)','execute')
   or not has_function_privilege('authenticated','public.kadr_quote(text,integer,date)','execute') then
  raise exception 'quote grant violation';end if;
 if (select writes_enabled from kadr_private.core_state) is distinct from false then
  raise exception 'test only valid while migration write gate closed';end if;
 select a.auth_id,s.id into actor,sid from kadr_private.app_users a
 join auth.sessions s on s.user_id=a.auth_id where a.active and a.role='admin' order by s.created_at desc limit 1;
 if actor is null then raise exception 'real admin session missing';end if;
 perform set_config('request.jwt.claim.sub',actor::text,true);
 perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','session_id',sid)::text,true);
 if public.kadr_session()->>'role'<>'admin' then raise exception 'wrong session';end if;
 foreach resource in array array['orders','clients','financials','payments','expenses','stock','inventory','calendar','content_metrics','production','design','catalog','materials','decisions','content','receipts','writeoffs'] loop
  data:=public.kadr_read(resource,null,200);
  if jsonb_typeof(data)<>'array' then raise exception 'resource % did not return array',resource;end if;
  allow:=allow+1;
 end loop;
 if allow<>17 then raise exception 'resource coverage mismatch';end if;
 if jsonb_array_length(public.kadr_read('orders',null,200))<>30 then raise exception 'order count mismatch';end if;
 quote:=public.kadr_quote('PH10',50,'2026-12-06');
 if (quote->>'base_per_sku')::numeric<>0.45 or (quote->>'indicative_total')::numeric<>22.50 then raise exception 'PH10 tier mismatch';end if;
 quote:=public.kadr_quote('S14',1,'2026-12-06');
 if (quote->>'promo_per_sku')::numeric<>960 or (quote->>'requires_individual_agreement')::boolean is distinct from true then raise exception 'seasonal promo mismatch';end if;
 quote:=public.kadr_quote('S14',1,'2027-01-02');
 if quote->>'promo_per_sku' is not null or (quote->>'display_per_sku')::numeric<>1200 then raise exception 'promo expiration mismatch';end if;
 quote:=public.kadr_quote('DS-CUSTOM',1,'2026-12-06');
 if quote->>'indicative_total' is not null or (quote->>'historical_not_for_sale')::boolean is distinct from true then raise exception 'historical SKU shown as active';end if;
 begin perform public.kadr_quote('PH10',0,'2026-12-06');raise exception 'bad quantity accepted';
 exception when invalid_parameter_value then null;end;
 begin perform public.kadr_read('import_rows',null,1);raise exception 'private staging disclosed';
 exception when invalid_parameter_value then null;end;
end $$;
