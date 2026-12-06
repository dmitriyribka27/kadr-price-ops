-- CORE 1.1.0 scheduled-finance-readiness. Synthetic admin JWT from an existing live session.
-- Verify read-only report, payment allocation, amount and security WITHOUT changing data.
DO $test$
DECLARE actor uuid; sid uuid; report jsonb; paid numeric; daily numeric; expected numeric;
BEGIN
 SELECT a.auth_id,s.id INTO actor,sid
 FROM kadr_private.app_users a JOIN auth.sessions s ON s.user_id=a.auth_id
 WHERE a.active AND a.role='admin' ORDER BY s.created_at DESC LIMIT 1;
 IF actor IS NULL OR sid IS NULL THEN RAISE EXCEPTION 'no active admin session'; END IF;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','session_id',sid)::text,true);
 report:=public.kadr_finance_report('2026-11-01','2026-12-31');
 SELECT coalesce(sum(received),0) INTO expected FROM kadr_private.payment_allocations;
 IF (report#>>'{orders,net_received_total}')::numeric IS DISTINCT FROM expected
 THEN RAISE EXCEPTION 'payment reconciliation failed';END IF;
 IF (report#>>'{orders,outstanding_total}')::numeric IS DISTINCT FROM
 (SELECT coalesce(sum(debt),0) FROM kadr_private.order_profit_verified)
 THEN RAISE EXCEPTION 'debt reconciliation failed';END IF;
 IF (report#>>'{orders,agreed_total}')::numeric IS DISTINCT FROM
 (SELECT coalesce(sum(agreed_price),0) FROM kadr_private.orders)
 THEN RAISE EXCEPTION 'agreed-price reconciliation failed';END IF;
 IF (report#>>'{profit_coverage,verified_orders}')::integer >
 (report#>>'{profit_coverage,agreed_orders}')::integer
 THEN RAISE EXCEPTION 'invalid profit coverage';END IF;
 IF (report->>'source') IS DISTINCT FROM 'Supabase CORE'
 OR (report->>'authoritative')::boolean IS DISTINCT FROM false
 THEN RAISE EXCEPTION 'cutover flag incorrect';END IF;
 IF has_function_privilege('anon','public.kadr_finance_report(date,date)','EXECUTE')
 THEN RAISE EXCEPTION 'anonymous finance reporting is accessible';END IF;
 IF (SELECT writes_enabled FROM kadr_private.core_state) IS DISTINCT FROM false
 THEN RAISE EXCEPTION 'write gate unexpectedly open';END IF;
END $test$;
