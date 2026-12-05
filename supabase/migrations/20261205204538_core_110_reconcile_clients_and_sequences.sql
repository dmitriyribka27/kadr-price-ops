-- KADR CORE 1.1.0: verified identical legacy contact for K-0001 / K-0009.
DO $$
DECLARE canonical uuid := '1d6ee869-a623-4275-866c-d7fbaf5d6a7a';
        duplicate uuid := '93d5b2a7-5199-42c4-91bc-e99ffbcc42c9';
BEGIN
 IF NOT EXISTS (
   SELECT 1 FROM kadr_private.clients a JOIN kadr_private.clients b ON a.id=canonical AND b.id=duplicate
   WHERE lower(btrim(a.name))=lower(btrim(b.name))
     AND lower(btrim(a.contact))=lower(btrim(b.contact))
     AND lower(btrim(coalesce(a.channel,'')))=lower(btrim(coalesce(b.channel,''))
 ) THEN RAISE EXCEPTION 'Duplicate identity assumptions no longer hold'; END IF;
 IF (SELECT count(*) FROM kadr_private.orders WHERE client_id IN(canonical,duplicate))<>2
 THEN RAISE EXCEPTION 'Expected exactly two linked orders'; END IF;
 UPDATE kadr_private.orders SET client_id=canonical WHERE client_id=duplicate;
 DELETE FROM kadr_private.clients WHERE id=duplicate;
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
