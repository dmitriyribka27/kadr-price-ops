-- CORE 1.1.0: isolate a complete logical relational graph in temporary tables.
-- No additional Supabase project/branch, no changes to live data. Auth mapped as id-only.
-- This confirms all current private records reconstruct with 38 FK constraints.
-- It does NOT replay migrations in a clean project or recreate Auth/Storage.
BEGIN;
DO $restore$
DECLARE t record; f record; row_count bigint; real_count bigint;
        source_hash text; temp_hash text; copied bigint:=0; tables_count int:=0; fks_count int:=0;
BEGIN
 IF (SELECT writes_enabled FROM kadr_private.core_state) IS DISTINCT FROM false
 THEN RAISE EXCEPTION 'refusing restore rehearsal with open write gate'; END IF;
 CREATE TEMP TABLE restore_auth_users ON COMMIT DROP AS SELECT id FROM auth.users;
 ALTER TABLE restore_auth_users ADD PRIMARY KEY (id);
 FOR t IN SELECT tablename FROM pg_tables WHERE schemaname='kadr_private' ORDER BY tablename LOOP
   EXECUTE format('CREATE TEMP TABLE %I (LIKE kadr_private.%I INCLUDING ALL) ON COMMIT DROP',t.tablename,t.tablename);
   EXECUTE format('INSERT INTO pg_temp.%I OVERRIDING SYSTEM VALUE SELECT * FROM kadr_private.%I',t.tablename,t.tablename);
   EXECUTE format('SELECT count(*),md5(coalesce(string_agg(to_jsonb(z)::text,E''\\n'' ORDER BY to_jsonb(z)::text),'''')) FROM pg_temp.%I z',t.tablename)
    INTO row_count,temp_hash;
   EXECUTE format('SELECT count(*),md5(coalesce(string_agg(to_jsonb(z)::text,E''\\n'' ORDER BY to_jsonb(z)::text),'''')) FROM kadr_private.%I z',t.tablename)
    INTO real_count,source_hash;
   IF row_count<>real_count OR source_hash IS DISTINCT FROM temp_hash
   THEN RAISE EXCEPTION 'restore mismatch on table %',t.tablename; END IF;
   copied:=copied+row_count;tables_count:=tables_count+1;
 END LOOP;
 FOR f IN SELECT c.conname, cl.relname child, pg_get_constraintdef(c.oid,true) def
  FROM pg_constraint c JOIN pg_class cl ON cl.oid=c.conrelid
  JOIN pg_namespace ns ON ns.oid=cl.relnamespace
  WHERE ns.nspname='kadr_private' AND c.contype='f' ORDER BY cl.relname,c.conname
 LOOP
   EXECUTE format('ALTER TABLE pg_temp.%I ADD CONSTRAINT %I %s',f.child,f.conname,
     replace(replace(f.def,'REFERENCES kadr_private.','REFERENCES pg_temp.'),
      'REFERENCES auth.users','REFERENCES pg_temp.restore_auth_users'));
   fks_count:=fks_count+1;
 END LOOP;
 IF tables_count<>37 OR fks_count<>38 OR copied<1500
 THEN RAISE EXCEPTION 'unexpected graph: % tables % FKs % rows',tables_count,fks_count,copied; END IF;
 RAISE NOTICE 'RESTORE DRILL PASS: % tables, % rows, % foreign keys',tables_count,copied,fks_count;
END $restore$;
COMMIT;
SELECT (SELECT writes_enabled FROM kadr_private.core_state) AS still_write_locked,
 (SELECT count(*) FROM kadr_private.orders) AS orders_unchanged,
 (SELECT count(*) FROM kadr_private.payments) AS payments_unchanged;
