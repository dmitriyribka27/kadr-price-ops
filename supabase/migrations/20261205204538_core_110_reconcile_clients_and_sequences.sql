-- KADR CORE 1.1: generic replayable reconciliation without client identifiers.
-- The live migration was applied after verifying one exact name/contact/channel duplicate.
-- Retain original source rows in private import staging for full provenance.
DO $$
DECLARE duplicates integer; k uuid; d uuid; token text;
BEGIN
 SELECT count(*) INTO duplicates FROM (
  SELECT lower(btrim(contact)) normalized
  FROM kadr_private.clients
  WHERE nullif(btrim(contact),'') IS NOT NULL
  GROUP BY lower(btrim(contact))
  HAVING count(*)>1
 ) q;
 IF duplicates>1 THEN RAISE EXCEPTION 'Multiple duplicate contact groups require manual reconciliation'; END IF;
 IF duplicates=1 THEN
  SELECT lower(btrim(contact)) INTO token
  FROM kadr_private.clients
  WHERE nullif(btrim(contact),'') IS NOT NULL
  GROUP BY lower(btrim(contact))
  HAVING count(*)>1;
  IF (SELECT count(*) FROM kadr_private.clients WHERE lower(btrim(contact))=token)<>2
   OR (SELECT count(DISTINCT lower(btrim(name))) FROM kadr_private.clients WHERE lower(btrim(contact))=token)<>1
   OR (SELECT count(DISTINCT lower(btrim(coalesce(channel,'')))) FROM kadr_private.clients WHERE lower(btrim(contact))=token)<>1
  THEN RAISE EXCEPTION 'Duplicate contacts do not have identical identity attributes'; END IF;
  SELECT c.id INTO k FROM kadr_private.clients c
   JOIN kadr_private.orders o ON o.client_id=c.id
   WHERE lower(btrim(c.contact))=token ORDER BY o.id LIMIT 1;
  SELECT id INTO d FROM kadr_private.clients WHERE lower(btrim(contact))=token AND id<>k;
  IF k IS NULL OR d IS NULL
   OR (SELECT count(*) FROM kadr_private.orders WHERE client_id IN (k,d))<>2
  THEN RAISE EXCEPTION 'Expected two linked orders'; END IF;
  UPDATE kadr_private.orders SET client_id=k WHERE client_id=d;
  DELETE FROM kadr_private.clients WHERE id=d;
 END IF;
END $$;

-- Keep sequence higher than imported IDs AND any rollback-smoke values.
DO $$
DECLARE entry record; max_imported bigint; sequence_current bigint;
BEGIN
 FOR entry IN SELECT * FROM (VALUES
  ('order_number','orders','K-'),
  ('payment_number','payments','PAY-'),
  ('expense_number','expenses','COST-'),
  ('production_number','production_batches','PR-'),
  ('design_number','design_tasks','DSG-'),
  ('receipt_number','stock_receipts','IN-'),
  ('writeoff_number','stock_writeoffs','WR-')
 ) AS v(seq_name,tbl,prefix)
 LOOP
  EXECUTE format('SELECT coalesce(max(substring(id from %L)::bigint),0) FROM kadr_private.%I WHERE id ~ %L',
   '^'||entry.prefix||'([0-9]+)$',entry.tbl,'^'||entry.prefix||'[0-9]+$') INTO max_imported;
  SELECT last_value INTO sequence_current FROM pg_sequences WHERE schemaname='kadr_private' AND sequencename=entry.seq_name;
  EXECUTE format('SELECT setval(%L::regclass,%s,true)', 'kadr_private.'||entry.seq_name,
    greatest(max_imported,coalesce(sequence_current,0),1));
 END LOOP;
END $$;
