-- Verified against private staging snapshot 2026-12-05, no live writes.
DO $$
DECLARE bad integer; n integer;
BEGIN
 IF (SELECT count(*) FROM kadr_private.orders)<>30 THEN RAISE EXCEPTION 'orders count mismatch'; END IF;
 IF (SELECT count(*) FROM kadr_private.clients)<>29 THEN RAISE EXCEPTION 'clients count mismatch'; END IF;
 IF (SELECT count(*) FROM kadr_private.payments)<>14 OR (SELECT sum(amount) FROM kadr_private.payments)<>1077 OR (SELECT sum(tips) FROM kadr_private.payments)<>8.70 THEN RAISE EXCEPTION 'payments mismatch'; END IF;
 IF (SELECT sum(agreed_price) FROM kadr_private.orders)<>1068.30 THEN RAISE EXCEPTION 'agreed mismatch'; END IF;
 IF (SELECT count(*) FROM kadr_private.catalog_skus)<>44 OR (SELECT count(*) FROM kadr_private.price_tiers)<>62 OR (SELECT count(*) FROM kadr_private.promotions)<>6 THEN RAISE EXCEPTION 'catalog mismatch'; END IF;
 IF (SELECT balance FROM kadr_private.stock_balances WHERE id='ESHANG-VINYL-A4')<>19 THEN RAISE EXCEPTION 'stock mismatch'; END IF;
 IF (SELECT count(*) FROM kadr_private.stock_balances WHERE history_complete=false)<>8 THEN RAISE EXCEPTION 'unknown inventory count mismatch'; END IF;
 IF NOT EXISTS (SELECT 1 FROM kadr_private.orders GROUP BY client_id HAVING count(*)>=2) THEN RAISE EXCEPTION 'client merge missing shared order association'; END IF;
 IF (SELECT count(*) FROM (SELECT lower(btrim(contact)) FROM kadr_private.clients WHERE nullif(btrim(contact),'') IS NOT NULL GROUP BY 1 HAVING count(*)>1) d)<>0 THEN RAISE EXCEPTION 'duplicate contacts'; END IF;
 IF (SELECT writes_enabled FROM kadr_private.core_state) THEN RAISE EXCEPTION 'gate unexpectedly enabled'; END IF;
 WITH b AS (SELECT source_key id,raw_values a FROM kadr_private.import_rows WHERE batch_id='e7fdf4cc-74b8-4e1b-bfb6-253602516eb2' AND sheet='CRM' AND row_number>1 AND source_key IS NOT NULL)
 SELECT count(*) INTO bad FROM b JOIN kadr_private.orders o ON o.id=b.id JOIN kadr_private.order_financials f ON f.id=o.id WHERE
 (o.agreed_price IS DISTINCT FROM nullif(b.a->>11,'')::numeric)
 OR coalesce(nullif(b.a->>13,'')::numeric,0)<>f.received
 OR coalesce(nullif(b.a->>44,'')::numeric,0)<>f.tips
 OR coalesce(nullif(b.a->>46,'')::numeric,0)<>coalesce(f.debt,0)
 OR o.status IS DISTINCT FROM b.a->>9;
 IF bad<>0 THEN RAISE EXCEPTION 'CRM/finance mismatches: %',bad; END IF;
 WITH b AS (SELECT source_key id,raw_values a FROM kadr_private.import_rows WHERE batch_id='e7fdf4cc-74b8-4e1b-bfb6-253602516eb2' AND sheet='Склад' AND row_number>1 AND source_key IS NOT NULL)
 SELECT count(*) INTO bad FROM b JOIN kadr_private.stock_balances s ON s.id=b.id WHERE
 (b.a->>6='да') IS DISTINCT FROM s.history_complete
 OR (s.counted_on IS NULL AND nullif(b.a->>7,'')::numeric IS DISTINCT FROM s.balance)
 OR (s.counted_on IS NOT NULL AND (
   s.control IS DISTINCT FROM 'OK'
   OR s.balance IS NULL
   OR NOT EXISTS (SELECT 1 FROM kadr_private.inventory_counts ic WHERE ic.sku=s.id AND ic.counted_on=s.counted_on)
 ));
 IF bad<>0 THEN RAISE EXCEPTION 'stock mismatches: %',bad; END IF;
 IF EXISTS(SELECT 1 FROM kadr_private.import_rows r JOIN kadr_private.production_batches p ON r.source_key=p.id WHERE r.batch_id='e7fdf4cc-74b8-4e1b-bfb6-253602516eb2' AND r.sheet='Производство' AND p.material_rate IS DISTINCT FROM round((r.raw_values->>7)::numeric,8)) THEN RAISE EXCEPTION 'unexplained precision mismatch'; END IF;
END $$;
-- Historical values are compared only until a newer confirmed inventory count. After count, verify append-only provenance and valid balance instead of assuming the old unknown Google balance persists.\n-- Run after any reimport. Source tails A/B rows 101+ inspected separately in backup.
