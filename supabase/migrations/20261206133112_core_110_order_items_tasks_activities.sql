
ALTER TABLE kadr_private.order_items ADD COLUMN IF NOT EXISTS line_no integer;
ALTER TABLE kadr_private.order_items ADD COLUMN IF NOT EXISTS note text;
ALTER TABLE kadr_private.order_items ADD CONSTRAINT order_items_line_positive CHECK(line_no>0);
CREATE UNIQUE INDEX order_items_order_position_unique ON kadr_private.order_items(order_id,line_no);

CREATE TABLE kadr_private.crm_tasks(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 title text NOT NULL CHECK(length(btrim(title)) BETWEEN 1 AND 500),
 client_id uuid REFERENCES kadr_private.clients(id),
 order_id text REFERENCES kadr_private.orders(id),
 due_at timestamptz NOT NULL,
 status text NOT NULL DEFAULT 'открыта' CHECK(status IN ('открыта','в работе','выполнена','отменена')),
 assignee text,note text,evidence text NOT NULL CHECK(length(btrim(evidence))>0),
 completed_at timestamptz,
 revision bigint NOT NULL DEFAULT 1 CHECK(revision>0),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK ((status='выполнена')=(completed_at IS NOT NULL))
);
CREATE INDEX crm_tasks_due_index ON kadr_private.crm_tasks(due_at,status);
CREATE INDEX crm_tasks_order_index ON kadr_private.crm_tasks(order_id);
CREATE INDEX crm_tasks_client_index ON kadr_private.crm_tasks(client_id);
CREATE TABLE kadr_private.client_activities(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 client_id uuid NOT NULL REFERENCES kadr_private.clients(id),
 order_id text REFERENCES kadr_private.orders(id),
 happened_at timestamptz NOT NULL,
 channel text NOT NULL CHECK(channel IN ('Telegram','WhatsApp','Instagram','Телефон','Email','Лично','Другое')),
 kind text NOT NULL CHECK(kind IN ('входящее','исходящее','встреча','заметка')),
 summary text NOT NULL CHECK(length(btrim(summary)) BETWEEN 1 AND 2000),
 evidence text NOT NULL CHECK(length(btrim(evidence))>0),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 actor_id uuid NOT NULL REFERENCES kadr_private.app_users(auth_id)
);
CREATE INDEX client_activities_order_index ON kadr_private.client_activities(order_id);
CREATE INDEX client_activities_client_time_index ON kadr_private.client_activities(client_id,happened_at DESC);
ALTER TABLE kadr_private.crm_tasks ENABLE ROW LEVEL SECURITY;
ALTER TABLE kadr_private.crm_tasks FORCE ROW LEVEL SECURITY;
ALTER TABLE kadr_private.client_activities ENABLE ROW LEVEL SECURITY;
ALTER TABLE kadr_private.client_activities FORCE ROW LEVEL SECURITY;
REVOKE ALL ON kadr_private.crm_tasks,kadr_private.client_activities FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION kadr_private.replace_order_items(request uuid,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SET search_path TO ''
AS $fn$
DECLARE a uuid; replay jsonb; o kadr_private.orders%rowtype; previous jsonb;
 line jsonb; pos integer:=0; sku_id text; qty numeric; rate numeric; ver text;
 current_items jsonb; out jsonb;
BEGIN
 a:=kadr_private.require_actor(true);
 replay:=kadr_private.begin_request(request,a,'replace_order_items',p);
 IF replay IS NOT NULL THEN RETURN replay; END IF;
 PERFORM kadr_private.check_keys(p,array['order_id','expected_revision','items','evidence']);
 PERFORM kadr_private.require_text(p,'evidence');
 IF jsonb_typeof(p->'items') IS DISTINCT FROM 'array' OR jsonb_array_length(p->'items')>40
 THEN RAISE EXCEPTION 'invalid items array' USING errcode='22023'; END IF;
 SELECT * INTO STRICT o FROM kadr_private.orders WHERE id=kadr_private.require_text(p,'order_id') FOR UPDATE;
 IF o.revision IS DISTINCT FROM (p->>'expected_revision')::bigint
 THEN RAISE EXCEPTION 'revision conflict' USING errcode='40001'; END IF;
 IF o.agreed_price IS NOT NULL OR o.status NOT IN
 ('Новая','Уточняем','Расчёт отправлен','Ждём ответа','Отложено')
 OR EXISTS(SELECT 1 FROM kadr_private.payments WHERE order_id=o.id)
 OR EXISTS(SELECT 1 FROM kadr_private.production_batches WHERE order_id=o.id)
 THEN RAISE EXCEPTION 'order composition locked after agreement; amendment required' USING errcode='55000'; END IF;
 SELECT coalesce(jsonb_agg(to_jsonb(i) ORDER BY i.line_no),'[]'::jsonb)
 INTO previous FROM kadr_private.order_items i WHERE order_id=o.id;
 DELETE FROM kadr_private.order_items WHERE order_id=o.id;
 FOR line IN SELECT value FROM jsonb_array_elements(p->'items') LOOP
  pos:=pos+1;
  PERFORM kadr_private.check_keys(line,array['sku','description','quantity','unit','unit_price','price_version','note']);
  sku_id:=nullif(btrim(line->>'sku'),'');
  IF sku_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM kadr_private.catalog_skus WHERE id=sku_id)
  THEN RAISE EXCEPTION 'unknown SKU' USING errcode='23503';END IF;
  qty:=(line->>'quantity')::numeric;rate:=kadr_private.money(line->'unit_price');ver:=nullif(btrim(line->>'price_version'),'');
  IF qty IS NULL OR qty<=0 OR qty>1000000 OR qty<>round(qty,3) THEN RAISE EXCEPTION 'invalid quantity' USING errcode='22023';END IF;
  IF ver IS NOT NULL AND NOT EXISTS(SELECT 1 FROM kadr_private.price_versions WHERE id=ver)
  THEN RAISE EXCEPTION 'unknown price version' USING errcode='23503';END IF;
  INSERT INTO kadr_private.order_items(order_id,line_no,sku,description,quantity,unit,unit_price,price_version,price_snapshot,note)
  VALUES(o.id,pos,sku_id,kadr_private.require_text(line,'description'),qty,
   nullif(btrim(line->>'unit'),''),rate,ver,
   jsonb_build_object('source','manual quote','evidence',p->>'evidence','captured_at',clock_timestamp(),'rate_confirmed',rate IS NOT NULL),
   nullif(btrim(line->>'note'),''));
 END LOOP;
 UPDATE kadr_private.orders SET revision=revision+1,updated_at=clock_timestamp() WHERE id=o.id;
 SELECT coalesce(jsonb_agg(to_jsonb(i) ORDER BY i.line_no),'[]'::jsonb)
 INTO current_items FROM kadr_private.order_items i WHERE order_id=o.id;
 out:=jsonb_build_object('id',o.id,'revision',o.revision+1,'items',current_items,
                         'agreed_price_unchanged',true);
 RETURN kadr_private.finish_request(request,a,'replace_order_items','order_items',o.id,
 jsonb_build_object('revision',o.revision,'items',previous),out);
END $fn$;

CREATE OR REPLACE FUNCTION kadr_private.create_task(request uuid,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SET search_path TO ''
AS $fn$
DECLARE a uuid; replay jsonb; rec kadr_private.crm_tasks%rowtype;
BEGIN
 a:=kadr_private.require_actor(true);
 replay:=kadr_private.begin_request(request,a,'create_task',p);
 IF replay IS NOT NULL THEN RETURN replay;END IF;
 PERFORM kadr_private.check_keys(p,array['title','due_at','client_id','order_id','assignee','note','evidence']);
 PERFORM kadr_private.require_text(p,'evidence');
 IF nullif(p->>'order_id','') IS NOT NULL AND NOT EXISTS
  (SELECT 1 FROM kadr_private.orders WHERE id=p->>'order_id')
 THEN RAISE EXCEPTION 'unknown order';END IF;
 IF nullif(p->>'client_id','') IS NOT NULL AND NOT EXISTS
  (SELECT 1 FROM kadr_private.clients WHERE id=(p->>'client_id')::uuid)
 THEN RAISE EXCEPTION 'unknown client';END IF;
 IF nullif(p->>'order_id','') IS NOT NULL AND nullif(p->>'client_id','') IS NOT NULL
 AND NOT EXISTS(SELECT 1 FROM kadr_private.orders WHERE id=p->>'order_id' AND client_id=(p->>'client_id')::uuid)
 THEN RAISE EXCEPTION 'order/client mismatch';END IF;
 INSERT INTO kadr_private.crm_tasks(title,due_at,client_id,order_id,assignee,note,evidence)
 VALUES(kadr_private.require_text(p,'title'),kadr_private.require_text(p,'due_at')::timestamptz,
 nullif(p->>'client_id','')::uuid,nullif(p->>'order_id',''),nullif(btrim(p->>'assignee'),''),
 nullif(btrim(p->>'note'),''),kadr_private.require_text(p,'evidence')) RETURNING * INTO rec;
 RETURN kadr_private.finish_request(request,a,'create_task','task',rec.id::text,null,to_jsonb(rec));
END $fn$;

CREATE OR REPLACE FUNCTION kadr_private.update_task(request uuid,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SET search_path TO ''
AS $fn$
DECLARE a uuid; replay jsonb; original kadr_private.crm_tasks%rowtype;
 rec kadr_private.crm_tasks%rowtype; target text;
BEGIN
 a:=kadr_private.require_actor(true);
 replay:=kadr_private.begin_request(request,a,'update_task',p);
 IF replay IS NOT NULL THEN RETURN replay;END IF;
 PERFORM kadr_private.check_keys(p,array['id','expected_revision','title','due_at','status','assignee','note','evidence']);
 SELECT * INTO STRICT original FROM kadr_private.crm_tasks
 WHERE id=kadr_private.require_text(p,'id')::uuid FOR UPDATE;
 IF original.revision IS DISTINCT FROM (p->>'expected_revision')::bigint
 THEN RAISE EXCEPTION 'revision conflict' USING errcode='40001';END IF;
 target:=coalesce(p->>'status',original.status);
 IF target NOT IN ('открыта','в работе','выполнена','отменена') THEN RAISE EXCEPTION 'unknown status';END IF;
 IF target IS DISTINCT FROM original.status THEN PERFORM kadr_private.require_text(p,'evidence');END IF;
 IF original.status='выполнена' AND target<>'выполнена'
 AND NOT EXISTS(SELECT 1 FROM kadr_private.app_users WHERE auth_id=a AND role='admin')
 THEN RAISE EXCEPTION 'admin required to reopen' USING errcode='42501';END IF;
 UPDATE kadr_private.crm_tasks SET revision=revision+1,updated_at=clock_timestamp(),
 title=CASE WHEN p?'title' THEN kadr_private.require_text(p,'title') ELSE original.title END,
 due_at=CASE WHEN p?'due_at' THEN kadr_private.require_text(p,'due_at')::timestamptz ELSE original.due_at END,
 status=target,completed_at=CASE WHEN target='выполнена' THEN coalesce(original.completed_at,clock_timestamp()) ELSE NULL END,
 assignee=CASE WHEN p?'assignee' THEN nullif(btrim(p->>'assignee'),'') ELSE original.assignee END,
 note=CASE WHEN p?'note' THEN nullif(btrim(p->>'note'),'') ELSE original.note END,
 evidence=CASE WHEN target IS DISTINCT FROM original.status THEN kadr_private.require_text(p,'evidence') ELSE original.evidence END
 WHERE id=original.id RETURNING * INTO rec;
 RETURN kadr_private.finish_request(request,a,'update_task','task',rec.id::text,to_jsonb(original),to_jsonb(rec));
END $fn$;

CREATE OR REPLACE FUNCTION kadr_private.record_client_activity(request uuid,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SET search_path TO ''
AS $fn$
DECLARE a uuid; replay jsonb; rec kadr_private.client_activities%rowtype; cid uuid;
BEGIN
 a:=kadr_private.require_actor(true);
 replay:=kadr_private.begin_request(request,a,'record_client_activity',p);
 IF replay IS NOT NULL THEN RETURN replay;END IF;
 PERFORM kadr_private.check_keys(p,array['client_id','order_id','happened_at','channel','kind','summary','evidence']);
 cid:=kadr_private.require_text(p,'client_id')::uuid;
 IF NOT EXISTS(SELECT 1 FROM kadr_private.clients WHERE id=cid) THEN RAISE EXCEPTION 'unknown client';END IF;
 IF nullif(p->>'order_id','') IS NOT NULL AND NOT EXISTS
 (SELECT 1 FROM kadr_private.orders WHERE id=p->>'order_id' AND client_id=cid)
 THEN RAISE EXCEPTION 'order/client mismatch';END IF;
 INSERT INTO kadr_private.client_activities(client_id,order_id,happened_at,channel,kind,summary,evidence,actor_id)
 VALUES(cid,nullif(p->>'order_id',''),kadr_private.require_text(p,'happened_at')::timestamptz,
 kadr_private.require_text(p,'channel'),kadr_private.require_text(p,'kind'),
 kadr_private.require_text(p,'summary'),kadr_private.require_text(p,'evidence'),a) RETURNING * INTO rec;
 RETURN kadr_private.finish_request(request,a,'record_client_activity','activity',rec.id::text,null,to_jsonb(rec));
END $fn$;

CREATE OR REPLACE VIEW kadr_private.calendar_events AS
 SELECT ('order:'||id||':next')::text id,id source_id,'заказ'::text entity,'следующее действие'::text kind,
 coalesce(next_action,product)::text title,next_action_at due_at,status,assignee
 FROM kadr_private.orders WHERE next_action_at IS NOT NULL
 UNION ALL SELECT ('order:'||id||':production'),id,'заказ','срок производства',product,production_deadline,status,assignee
 FROM kadr_private.orders WHERE production_deadline IS NOT NULL
 UNION ALL SELECT ('order:'||id||':delivery'),id,'заказ','выдача',product,delivery_at,status,assignee
 FROM kadr_private.orders WHERE delivery_at IS NOT NULL
 UNION ALL SELECT ('design:'||id||':deadline'),id,'дизайн','срок дизайна',title,deadline,status,assignee
 FROM kadr_private.design_tasks WHERE deadline IS NOT NULL
 UNION ALL SELECT ('design:'||id||':next'),id,'дизайн','следующее действие',title,next_action_at,status,assignee
 FROM kadr_private.design_tasks WHERE next_action_at IS NOT NULL
 UNION ALL SELECT ('task:'||id::text),id::text,'задача','задача',title,due_at,status,assignee
 FROM kadr_private.crm_tasks WHERE status NOT IN ('выполнена','отменена');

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
 when 'replace_order_items' then return kadr_private.replace_order_items(request_id,payload);
 when 'create_task' then return kadr_private.create_task(request_id,payload);
 when 'update_task' then return kadr_private.update_task(request_id,payload);
 when 'record_client_activity' then return kadr_private.record_client_activity(request_id,payload);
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

 when 'order_items' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.order_items where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'tasks' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.crm_tasks where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'activities' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.client_activities where after_id is null or id::text>after_id order by id::text limit page_size) q;
 when 'content_metrics' then select coalesce(jsonb_agg(to_jsonb(q) order by q.id::text),'[]'::jsonb) into result from (select * from kadr_private.content_metrics where after_id is null or id::text>after_id order by id::text limit page_size) q;
 else raise exception 'unknown resource' using errcode='22023';
 end case;
 return result;
end $function$
;
