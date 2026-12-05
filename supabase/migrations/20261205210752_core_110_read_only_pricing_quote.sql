-- Public read-only catalog quote: authenticate and check membership inside function.
CREATE OR REPLACE FUNCTION public.kadr_quote(p_sku text, p_quantity integer DEFAULT 1, p_on date DEFAULT CURRENT_DATE)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare sku_record record; t record; pr record; selected_version text; active_day date; result jsonb; base_amount numeric; displayed_amount numeric;
begin
 perform kadr_private.require_session(false);
 if p_sku is null or length(p_sku)>100 or p_quantity is null or p_quantity<1 or p_quantity>1000000 then
  raise exception 'invalid quote inputs' using errcode='22023';
 end if;
 active_day:=coalesce(p_on,current_date);
 select * into sku_record from kadr_private.catalog_skus where id=p_sku;
 if not found then raise exception 'unknown SKU' using errcode='22023'; end if;
 select v.id into selected_version from kadr_private.price_versions v
 where v.effective_at < ((active_day+1)::timestamp at time zone 'Asia/Tbilisi')
 order by v.effective_at desc,v.id desc limit 1;
 if selected_version is null then raise exception 'no applicable price version' using errcode='22023';end if;
 select * into t from kadr_private.price_tiers where version=selected_version and sku=p_sku
 and min_quantity<=p_quantity and (max_quantity is null or max_quantity>=p_quantity)
 order by min_quantity desc limit 1;
 if not found then raise exception 'no applicable price tier' using errcode='22023';end if;
 base_amount:=t.price;
 select * into pr from kadr_private.promotions
 where sku=p_sku and version=selected_version and starts_on<=active_day and ends_on>=active_day
 and base_price=base_amount
 order by promo_price asc limit 1;
 displayed_amount:=case when pr.id is not null then pr.promo_price else base_amount end;
 result:=jsonb_build_object(
  'sku',sku_record.id,'name',sku_record.name,'website_id',sku_record.website_id,
  'status',sku_record.status,'availability',sku_record.availability,
  'price_model',sku_record.price_model,'quantity',p_quantity,'sale_unit',sku_record.sale_unit,
  'version',selected_version,'as_of',active_day,
  'min_quantity',t.min_quantity,'max_quantity',t.max_quantity,
  'base_per_sku',base_amount,'promo_per_sku',case when pr.id is not null then pr.promo_price else null end,
  'display_per_sku',displayed_amount,
  'indicative_total',case when sku_record.price_model='historical' then null else displayed_amount*p_quantity end,
  'promotion_conditions',case when pr.id is not null then pr.conditions else null end,
  'requires_individual_agreement',sku_record.price_model<>'fixed',
  'historical_not_for_sale',sku_record.price_model='historical' or sku_record.website_id is null,
  'warning',case when sku_record.price_model='historical' or sku_record.website_id is null then 'историческая или неопубликованная позиция: не продавать автоматически'
                when sku_record.price_model='from' then 'цена «от»: расчёт предварительный, требуется индивидуальное согласование'
                else 'цена справочная; итог фиксируется отдельным подтверждённым соглашением' end
 );
 return result;
end $function$

revoke all on function public.kadr_quote(text,integer,date) from public, anon, authenticated;
grant execute on function public.kadr_quote(text,integer,date) to authenticated;
