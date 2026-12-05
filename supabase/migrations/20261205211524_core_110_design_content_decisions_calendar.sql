-- Complete business modules without falsifying historical completion/publication.
create sequence kadr_private.content_number;
create sequence kadr_private.decision_number;
select setval('kadr_private.content_number',
 greatest(1,(select coalesce(max(substring(id from '^CNT-([0-9]+)$')::bigint),0) from kadr_private.content_records)),true);
select setval('kadr_private.decision_number',
 greatest(1,(select coalesce(max(substring(id from '^D-([0-9]+)$')::bigint),0) from kadr_private.decisions)),true);
alter table kadr_private.content_records add column revision bigint not null default 1;
alter table kadr_private.content_records add column updated_at timestamptz not null default now();
alter table kadr_private.content_metrics add constraint metrics_nonnegative check(
 (views is null or views>=0) and (reactions is null or reactions>=0)
 and (comments is null or comments>=0) and (reposts is null or reposts>=0)
 and (leads is null or leads>=0)
);
create trigger metric_snapshots_immutable before update or delete on kadr_private.content_metrics
 for each row execute function kadr_private.reject_mutation();
create trigger decisions_immutable before update or delete on kadr_private.decisions
 for each row execute function kadr_private.reject_mutation();

create function kadr_private.create_design_task(p_request uuid,p jsonb) returns jsonb
language plpgsql set search_path='' as $$
declare actor uuid; replay jsonb; v kadr_private.design_tasks%rowtype; target text; details_value jsonb;
begin
 actor:=kadr_private.require_actor(true); replay:=kadr_private.begin_request(p_request,actor,'create_design_task',p);if replay is not null then return replay;end if;
 perform kadr_private.check_keys(p,array['title','order_id','deadline','next_action_at','assignee','details']);
 target:=nullif(btrim(p->>'order_id'),'');
 if target is not null and not exists(select 1 from kadr_private.orders where id=target) then raise exception 'unknown order';end if;
 details_value:=coalesce(p->'details','{}'::jsonb);
 if jsonb_typeof(details_value)<>'object' then raise exception 'design details must be object';end if;
 insert into kadr_private.design_tasks(id,order_id,title,status,deadline,next_action_at,assignee,details)
 values(kadr_private.next_id('DSG','kadr_private.design_number'::regclass),target,kadr_private.require_text(p,'title'),
 'Новая',nullif(p->>'deadline','')::timestamptz,nullif(p->>'next_action_at','')::timestamptz,
 nullif(btrim(p->>'assignee'),''),details_value) returning * into v;
 return kadr_private.finish_request(p_request,actor,'create_design_task','design',v.id,null,to_jsonb(v));
end $$;

create function kadr_private.update_design_task(p_request uuid,p jsonb) returns jsonb
language plpgsql set search_path='' as $$
declare actor uuid; replay jsonb; original kadr_private.design_tasks%rowtype; v kadr_private.design_tasks%rowtype; target text;
begin
 actor:=kadr_private.require_actor(true);replay:=kadr_private.begin_request(p_request,actor,'update_design_task',p);if replay is not null then return replay;end if;
 perform kadr_private.check_keys(p,array['id','expected_revision','title','status','deadline','next_action_at','assignee','details','evidence']);
 select * into strict original from kadr_private.design_tasks where id=kadr_private.require_text(p,'id') for update;
 if original.revision is distinct from (p->>'expected_revision')::bigint then raise exception 'revision conflict' using errcode='40001';end if;
 target:=coalesce(p->>'status',original.status);
 if target not in ('Новая','В работе','На согласовании','Завершено','Отложено','Отменено') then raise exception 'invalid design status';end if;
 if target is distinct from original.status then
  perform kadr_private.require_text(p,'evidence');
  if original.status='Завершено' and not exists(select 1 from kadr_private.app_users where auth_id=actor and role='admin')
   then raise exception 'admin required to reopen completed task' using errcode='42501';end if;
 end if;
 if p?'details' and jsonb_typeof(p->'details')<>'object' then raise exception 'design details must be object';end if;
 update kadr_private.design_tasks set revision=revision+1,
  title=case when p?'title' then kadr_private.require_text(p,'title') else original.title end,
  status=target,
  deadline=case when p?'deadline' then nullif(p->>'deadline','')::timestamptz else original.deadline end,
  next_action_at=case when p?'next_action_at' then nullif(p->>'next_action_at','')::timestamptz else original.next_action_at end,
  assignee=case when p?'assignee' then nullif(btrim(p->>'assignee'),'') else original.assignee end,
  details=case when p?'details' then p->'details' else original.details end
 where id=original.id returning * into v;
 return kadr_private.finish_request(p_request,actor,'update_design_task','design',v.id,to_jsonb(original),to_jsonb(v));
end $$;

create function kadr_private.create_content(p_request uuid,p jsonb) returns jsonb
language plpgsql set search_path='' as $$
declare actor uuid; replay jsonb; v kadr_private.content_records%rowtype; oid text;
begin
 actor:=kadr_private.require_actor(true);replay:=kadr_private.begin_request(p_request,actor,'create_content',p);if replay is not null then return replay;end if;
 perform kadr_private.check_keys(p,array['platform','topic','effective_date','url','order_id','note']);
 oid:=nullif(btrim(p->>'order_id'),'');
 if oid is not null and not exists(select 1 from kadr_private.orders where id=oid) then raise exception 'unknown order';end if;
 insert into kadr_private.content_records(id,effective_date,platform,topic,url,status,order_id,note)
 values(kadr_private.next_id('CNT','kadr_private.content_number'::regclass),
 nullif(p->>'effective_date','')::date,kadr_private.require_text(p,'platform'),
 kadr_private.require_text(p,'topic'),nullif(btrim(p->>'url'),''),'запланировано',oid,p->>'note') returning * into v;
 return kadr_private.finish_request(p_request,actor,'create_content','content',v.id,null,to_jsonb(v));
end $$;

create function kadr_private.update_content(p_request uuid,p jsonb) returns jsonb
language plpgsql set search_path='' as $$
declare actor uuid; replay jsonb; original kadr_private.content_records%rowtype; v kadr_private.content_records%rowtype; target text; pub_date date;
begin
 actor:=kadr_private.require_actor(true);replay:=kadr_private.begin_request(p_request,actor,'update_content',p);if replay is not null then return replay;end if;
 perform kadr_private.check_keys(p,array['id','expected_revision','platform','topic','effective_date','url','status','note','evidence']);
 select * into strict original from kadr_private.content_records where id=kadr_private.require_text(p,'id') for update;
 if original.revision is distinct from (p->>'expected_revision')::bigint then raise exception 'revision conflict' using errcode='40001';end if;
 target:=coalesce(p->>'status',original.status);
 if target not in ('запланировано','готово','опубликовано','отложено','отменено') then raise exception 'invalid content status';end if;
 pub_date:=case when p?'effective_date' then nullif(p->>'effective_date','')::date else original.effective_date end;
 if target is distinct from original.status then perform kadr_private.require_text(p,'evidence');end if;
 if target='опубликовано' and (pub_date is null or pub_date>(now() at time zone 'Asia/Tbilisi')::date) then raise exception 'publication requires confirmed past/present date';end if;
 if original.status='опубликовано' and target<>'опубликовано' and not exists(select 1 from kadr_private.app_users where auth_id=actor and role='admin')
 then raise exception 'admin required to correct published status' using errcode='42501';end if;
 update kadr_private.content_records set revision=revision+1,updated_at=now(),
 platform=case when p?'platform' then kadr_private.require_text(p,'platform') else original.platform end,
 topic=case when p?'topic' then kadr_private.require_text(p,'topic') else original.topic end,
 effective_date=pub_date,
 url=case when p?'url' then nullif(btrim(p->>'url'),'') else original.url end,
 status=target,
 note=case when p?'note' then p->>'note' else original.note end
 where id=original.id returning * into v;
 return kadr_private.finish_request(p_request,actor,'update_content','content',v.id,to_jsonb(original),to_jsonb(v));
end $$;

create function kadr_private.record_content_metrics(p_request uuid,p jsonb) returns jsonb
language plpgsql set search_path='' as $$
declare actor uuid; replay jsonb; v kadr_private.content_metrics%rowtype; k text; n numeric;
begin
 actor:=kadr_private.require_actor(true);replay:=kadr_private.begin_request(p_request,actor,'record_content_metrics',p);if replay is not null then return replay;end if;
 perform kadr_private.check_keys(p,array['content_id','measured_on','views','reactions','comments','reposts','leads','source']);
 perform 1 from kadr_private.content_records where id=kadr_private.require_text(p,'content_id') for share;
 if not found then raise exception 'unknown content';end if;
 if kadr_private.require_text(p,'measured_on')::date>(now() at time zone 'Asia/Tbilisi')::date
 then raise exception 'future metrics date invalid';end if;
 perform kadr_private.require_text(p,'source');
 if not (p?'views' or p?'reactions' or p?'comments' or p?'reposts' or p?'leads') then raise exception 'no metrics supplied';end if;
 foreach k in array array['views','reactions','comments','reposts','leads'] loop
  if p?k then
    if jsonb_typeof(p->k)<>'number' then raise exception 'metric must be numeric';end if;
    n:=(p->>k)::numeric;
    if n<0 or n>1000000000 or n<>trunc(n) then raise exception 'metric must be nonnegative integer';end if;
  end if;
 end loop;
 insert into kadr_private.content_metrics(content_id,measured_on,views,reactions,comments,reposts,leads,source)
 values(p->>'content_id',(p->>'measured_on')::date,nullif(p->>'views','')::bigint,
 nullif(p->>'reactions','')::bigint,nullif(p->>'comments','')::bigint,
 nullif(p->>'reposts','')::bigint,nullif(p->>'leads','')::bigint,p->>'source') returning * into v;
 return kadr_private.finish_request(p_request,actor,'record_content_metrics','content_metric',v.id::text,null,to_jsonb(v));
end $$;

create function kadr_private.record_decision(p_request uuid,p jsonb) returns jsonb
language plpgsql set search_path='' as $$
declare actor uuid; replay jsonb; v kadr_private.decisions%rowtype;
begin
 actor:=kadr_private.require_actor(true);replay:=kadr_private.begin_request(p_request,actor,'record_decision',p);if replay is not null then return replay;end if;
 perform kadr_private.check_keys(p,array['effective_date','area','decision','source','note']);
 if not exists(select 1 from kadr_private.app_users where auth_id=actor and role='admin' and active)
 then raise exception 'admin required' using errcode='42501';end if;
 insert into kadr_private.decisions(id,effective_date,area,decision,status,source,note)
 values(kadr_private.next_id('D','kadr_private.decision_number'::regclass),
 kadr_private.require_text(p,'effective_date')::date,kadr_private.require_text(p,'area'),
 kadr_private.require_text(p,'decision'),'подтверждено',
 kadr_private.require_text(p,'source'),p->>'note') returning * into v;
 return kadr_private.finish_request(p_request,actor,'record_decision','decision',v.id,null,to_jsonb(v));
end $$;

-- Unified deadline feed, no fabricated events for missing due dates.
create view kadr_private.calendar_events with (security_invoker=true) as
select 'order:'||id||':next' as id,id as source_id,'заказ'::text as entity,'следующее действие'::text as kind,
 coalesce(next_action,product) as title,next_action_at as due_at,status,assignee from kadr_private.orders where next_action_at is not null
union all select 'order:'||id||':production',id,'заказ','срок производства',product,production_deadline,status,assignee
 from kadr_private.orders where production_deadline is not null
union all select 'order:'||id||':delivery',id,'заказ','выдача',product,delivery_at,status,assignee
 from kadr_private.orders where delivery_at is not null
union all select 'design:'||id||':deadline',id,'дизайн','срок дизайна',title,deadline,status,assignee
 from kadr_private.design_tasks where deadline is not null
union all select 'design:'||id||':next',id,'дизайн','следующее действие',title,next_action_at,status,assignee
 from kadr_private.design_tasks where next_action_at is not null;

revoke all on all functions in schema kadr_private from public,anon,authenticated;
revoke all on kadr_private.calendar_events from public,anon,authenticated;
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
 when 'create_design_task' then return kadr_private.create_design_task(request_id,payload);
 when 'update_design_task' then return kadr_private.update_design_task(request_id,payload);
 when 'create_content' then return kadr_private.create_content(request_id,payload);
 when 'update_content' then return kadr_private.update_content(request_id,payload);
 when 'record_content_metrics' then return kadr_private.record_content_metrics(request_id,payload);
 when 'record_decision' then return kadr_private.record_decision(request_id,payload);
 else raise exception 'unknown operation' using errcode='22023';
 end case;
end $function$
;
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
 when 'content_metrics' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.content_metrics where after_id is null or id::text>after_id order by id::text limit page_size) q;
 else raise exception 'unknown resource' using errcode='22023';
 end case;
 return result;
end $function$
;

revoke all on function public.kadr_command(text,uuid,jsonb), public.kadr_read(text,text,integer) from public,anon,authenticated;
grant execute on function public.kadr_command(text,uuid,jsonb), public.kadr_read(text,text,integer) to authenticated;
