
create function kadr_private.require_session(p_write boolean) returns uuid language plpgsql set search_path='' as $$
declare a uuid; sid uuid;
begin
 a:=kadr_private.require_actor(p_write);
 sid:=(auth.jwt()->>'session_id')::uuid;
 if sid is null or not exists(select 1 from auth.sessions where id=sid and user_id=a and (not_after is null or not_after>now())) then raise exception 'session invalid' using errcode='42501'; end if;
 return a;
end $$;
create function public.kadr_session() returns jsonb language plpgsql security definer set search_path='' as $$
declare a uuid; r jsonb;
begin
 a:=kadr_private.require_session(false);
 select jsonb_build_object('id',auth_id,'name',display_name,'role',role,'writes_enabled',(select writes_enabled from kadr_private.core_state)) into strict r from kadr_private.app_users where auth_id=a;
 return r;
end $$;
create function public.kadr_command(operation text, request_id uuid, payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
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
 else raise exception 'unknown operation' using errcode='22023';
 end case;
end $$;
create function public.kadr_read(resource text, after_id text default null, page_size integer default 100) returns jsonb language plpgsql security definer set search_path='' as $$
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
 else raise exception 'unknown resource' using errcode='22023';
 end case;
 return result;
end $$;
revoke all on function public.kadr_session() from public,anon,authenticated;
revoke all on function public.kadr_command(text,uuid,jsonb) from public,anon,authenticated;
revoke all on function public.kadr_read(text,text,integer) from public,anon,authenticated;
grant execute on function public.kadr_session(),public.kadr_command(text,uuid,jsonb),public.kadr_read(text,text,integer) to authenticated;
revoke all on all functions in schema kadr_private from public,anon,authenticated;
