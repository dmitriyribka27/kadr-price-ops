create schema kadr_private;
create extension if not exists btree_gist with schema extensions;
set local search_path = pg_catalog, extensions;
revoke all on schema kadr_private from public, anon, authenticated;
create table kadr_private.app_users (
 auth_id uuid primary key references auth.users(id), display_name text not null,
 role text not null check(role in ('admin','operator','viewer')), active boolean not null default false,
 created_at timestamptz not null default now()
);
create table kadr_private.import_batches (
 id uuid primary key default gen_random_uuid(), source text not null, started_at timestamptz not null default now(),
 completed_at timestamptz, status text not null default 'staging' check(status in ('staging','validated','applied','rejected')),
 reconciliation jsonb not null default '{}'::jsonb
);
create table kadr_private.import_rows (
 batch_id uuid not null references kadr_private.import_batches(id), sheet text not null,
 row_number integer not null check(row_number>0), source_key text, raw_values jsonb not null,
 raw_formulas jsonb, primary key(batch_id,sheet,row_number)
);
create table kadr_private.clients (
 id uuid primary key default gen_random_uuid(), name text not null check(btrim(name)<>''), contact text,
 channel text, additional_contacts text, created_at timestamptz not null default now()
);
create table kadr_private.price_versions (
 id text primary key, source_revision text not null, effective_at timestamptz not null,
 created_at timestamptz not null default now()
);
create table kadr_private.material_skus (
 id text primary key, name text not null, unit text not null,
 history_complete boolean not null default false
);
create table kadr_private.material_packages (
 id text primary key, stock_sku text references kadr_private.material_skus(id),
 name text not null, format text, density_gsm numeric check(density_gsm>0),
 pack_quantity numeric check(pack_quantity>0), pack_price numeric(14,2) check(pack_price>=0),
 status text, source text, limitations text
);
create table kadr_private.cost_rates (
 id text not null, version text not null, name text not null, format text,
 rate numeric(18,8) check(rate>=0), unit text not null, effective_date date, source text,
 primary key(id,version)
);
create table kadr_private.ink_profiles (
 id text primary key, name text not null, rate_id text, rate_version text,
 foreign key(rate_id,rate_version) references kadr_private.cost_rates(id,version) match full
);
create table kadr_private.ink_products (
 id text primary key, name text not null, volume_ml numeric check(volume_ml>0),
 price numeric(14,2) check(price>=0), page_yield numeric check(page_yield>0), note text
);
create table kadr_private.catalog_skus (
 id text primary key, website_id text unique, category text, name text not null,
 sale_unit text, price_model text not null check(price_model in ('fixed','from','historical')),
 description text, payment_terms text, availability text, status text, source text, note text
);
create table kadr_private.technical_cards (
 sku text primary key references kadr_private.catalog_skus(id), material_id text references kadr_private.material_packages(id),
 ink_profile text references kadr_private.ink_profiles(id), units_per_sku numeric check(units_per_sku>0),
 yield_per_sheet numeric check(yield_per_sheet>0), sides_per_sheet integer check(sides_per_sheet between 1 and 2),
 no_material boolean not null default false,
 check(not no_material or material_id is null)
);
create table kadr_private.price_tiers (
 version text not null references kadr_private.price_versions(id), sku text not null references kadr_private.catalog_skus(id),
 min_quantity integer not null check(min_quantity>0), max_quantity integer,
 price numeric(14,2) not null check(price>=0), primary key(version,sku,min_quantity),
 check(max_quantity is null or max_quantity>=min_quantity),
 exclude using gist (int4range(min_quantity,max_quantity,'[]') with &&, version with =, sku with =)
);

create table kadr_private.promotions (
 id uuid primary key default gen_random_uuid(), sku text not null references kadr_private.catalog_skus(id),
 version text not null references kadr_private.price_versions(id), starts_on date not null, ends_on date not null,
 base_price numeric(14,2) not null check(base_price>=0), promo_price numeric(14,2) not null check(promo_price>=0),
 conditions text, source text, check(ends_on>=starts_on and promo_price<=base_price),
 exclude using gist (sku with =, version with =, daterange(starts_on,ends_on,'[]') with &&)
);
create table kadr_private.catalog_addons (
 id text primary key, name text not null, related_sku text references kadr_private.catalog_skus(id),
 price numeric(14,2) check(price>=0), unit text, status text, conditions text, source text
);
create sequence kadr_private.order_number;
create table kadr_private.orders (
 id text primary key check(id ~ '^K-[0-9]+$'), client_id uuid references kadr_private.clients(id),
 created_at timestamptz, updated_at timestamptz not null default now(), revision bigint not null default 1 check(revision>0),
 status text not null check(status in ('Новая','Уточняем','Расчёт отправлен','Ждём ответа','Согласована','Оплачена','В работе','Готова','Выдана','Отложено','Закрыта без заказа')),
 product text, parameters text, quantity numeric check(quantity>=0), quantity_unit text,
 proposed_price numeric(14,2) check(proposed_price>=0), agreed_price numeric(14,2) check(agreed_price>=0),
 price_version text references kadr_private.price_versions(id), legacy_price_version text,
 actual_cost_complete boolean, estimate_complete boolean, estimate_basis text,
 design text, format text, material text, sides_color text, finishing text,
 production_deadline timestamptz, delivery_at timestamptz, next_action text, next_action_at timestamptz,
 assignee text, source text, lead_source text, legacy_fields jsonb not null default '{}'::jsonb
);
create table kadr_private.order_items (
 id uuid primary key default gen_random_uuid(), order_id text not null references kadr_private.orders(id),
 sku text references kadr_private.catalog_skus(id), description text not null,
 quantity numeric not null check(quantity>0), unit text, unit_price numeric(14,2) check(unit_price>=0),
 price_version text references kadr_private.price_versions(id), price_snapshot jsonb
);
create table kadr_private.design_tasks (
 id text primary key, order_id text references kadr_private.orders(id), title text not null,
 status text, revision bigint not null default 1 check(revision>0), deadline timestamptz,
 next_action_at timestamptz, assignee text, details jsonb not null default '{}'::jsonb
);
create table kadr_private.payments (
 id text primary key, order_id text not null references kadr_private.orders(id), effective_date date,
 recorded_at timestamptz not null default now(), amount numeric(14,2) not null check(amount>0),
 tips numeric(14,2) not null default 0 check(tips>=0 and tips<=amount),
 method text, payment_type text, evidence text, note text, external_id text unique,
 request_key text unique, reverses_id text unique references kadr_private.payments(id),
 check(reverses_id is null or reverses_id<>id)
);
create table kadr_private.expenses (
 id text primary key, order_id text references kadr_private.orders(id), effective_date date,
 recorded_at timestamptz not null default now(), category text,
 fact_type text not null check(fact_type in ('факт','оценка')), amount numeric(14,2) not null check(amount>=0),
 accounting_kind text, money_movement text, evidence text, note text,
 external_id text unique, request_key text unique
);
create table kadr_private.stock_receipts (
 id text primary key, sku text not null references kadr_private.material_skus(id), received_on date,
 quantity numeric not null check(quantity>0), cost numeric(14,2) check(cost>=0),
 expense_id text references kadr_private.expenses(id), status text not null, evidence text, note text
);
create table kadr_private.stock_writeoffs (
 id text primary key, sku text not null references kadr_private.material_skus(id), order_id text references kadr_private.orders(id),
 effective_date date, quantity numeric not null check(quantity>0), unit_rate numeric(18,8) check(unit_rate>=0),
 reason text, evidence text, status text not null, note text
);
create table kadr_private.production_batches (
 id text primary key, order_id text not null references kadr_private.orders(id), sku text not null references kadr_private.material_skus(id),
 good_sheets integer check(good_sheets>=0), waste_sheets integer check(waste_sheets>=0),
 printed_sides integer check(printed_sides>=0), material_rate numeric(18,8) check(material_rate>=0),
 ink_rate numeric(18,8) check(ink_rate>=0), rate_version text, evidence text,
 material_mode text not null check(material_mode in ('оценка','факт отдельно')),
 stock_consumption_mode text not null check(stock_consumption_mode in ('production','linked_writeoff','unresolved')),
 status text not null, note text, legacy_fact_link text
);
create table kadr_private.production_writeoffs (
 production_id text not null references kadr_private.production_batches(id),
 writeoff_id text not null unique references kadr_private.stock_writeoffs(id), primary key(production_id,writeoff_id)
);
create table kadr_private.production_expenses (
 production_id text not null references kadr_private.production_batches(id),
 expense_id text not null references kadr_private.expenses(id), primary key(production_id,expense_id)
);
create table kadr_private.inventory_counts (
 id uuid primary key default gen_random_uuid(), sku text not null references kadr_private.material_skus(id),
 counted_on date, quantity numeric check(quantity>=0), evidence text, recorded_at timestamptz not null default now()
);
create table kadr_private.content_records (
 id text primary key, effective_date date, platform text, topic text, url text, status text,
 order_id text references kadr_private.orders(id), note text
);
create table kadr_private.content_metrics (
 id uuid primary key default gen_random_uuid(), content_id text not null references kadr_private.content_records(id),
 measured_on date, views bigint check(views>=0), reactions bigint check(reactions>=0),
 comments bigint check(comments>=0), reposts bigint check(reposts>=0), leads bigint check(leads>=0), source text
);
create table kadr_private.decisions (
 id text primary key, effective_date date, area text, decision text not null, status text, source text, note text
);
create table kadr_private.website_records (
 id text primary key, section text, parameter text, value text, status text, effective_date date, note text
);
create table kadr_private.resources (
 id uuid primary key default gen_random_uuid(), name text not null, url text, rule text
);
create table kadr_private.source_evidence (
 id uuid primary key default gen_random_uuid(), subject text not null, value text, status text, effective_date date, source text
);
create table kadr_private.procurement_plans (
 id text primary key, name text not null, type text, priority text, status text, estimate numeric check(estimate>=0),
 currency_unit text, reliability text, criteria text, supplier text, url text, checked_on date, note text
);
create table kadr_private.catalog_reconciliation (
 version text not null references kadr_private.price_versions(id), website_id text not null,
 sku text references kadr_private.catalog_skus(id), snapshot jsonb not null, primary key(version,website_id)
);
create table kadr_private.operation_requests (
 request_id uuid primary key, actor_id uuid not null references kadr_private.app_users(auth_id),
 operation text not null, payload jsonb not null, result jsonb, recorded_at timestamptz not null default now()
);
create table kadr_private.audit_log (
 id bigint generated always as identity primary key, actor_id uuid, operation text not null,
 entity_type text not null, entity_id text not null, before_value jsonb, after_value jsonb,
 request_id uuid references kadr_private.operation_requests(request_id), recorded_at timestamptz not null default now()
);
create index orders_client_idx on kadr_private.orders(client_id);
create index payments_order_idx on kadr_private.payments(order_id);
create index expenses_order_idx on kadr_private.expenses(order_id);
create index production_order_idx on kadr_private.production_batches(order_id);
create index production_sku_idx on kadr_private.production_batches(sku);
create index receipts_sku_idx on kadr_private.stock_receipts(sku);
create index writeoffs_sku_idx on kadr_private.stock_writeoffs(sku);
create index writeoffs_order_idx on kadr_private.stock_writeoffs(order_id);
create index designs_order_idx on kadr_private.design_tasks(order_id);
create index items_order_idx on kadr_private.order_items(order_id);
create index audit_entity_idx on kadr_private.audit_log(entity_type,entity_id);
do $$
declare t record;
begin
 for t in select tablename from pg_catalog.pg_tables where schemaname='kadr_private' loop
 execute format('alter table kadr_private.%I enable row level security',t.tablename);
 end loop;
end $$;
revoke all on all tables in schema kadr_private from public,anon,authenticated;
revoke all on all sequences in schema kadr_private from public,anon,authenticated;
alter default privileges in schema kadr_private revoke all on tables from public,anon,authenticated;
alter default privileges in schema kadr_private revoke all on sequences from public,anon,authenticated;
alter default privileges in schema kadr_private revoke execute on functions from public,anon,authenticated;
