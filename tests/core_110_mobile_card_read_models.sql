DO $test$ DECLARE actor uuid; sid uuid; cards jsonb; clients jsonb; actions jsonb;
BEGIN
 SELECT a.auth_id,s.id INTO actor,sid FROM kadr_private.app_users a JOIN auth.sessions s ON s.user_id=a.auth_id
 WHERE a.active AND a.role='admin' ORDER BY s.created_at DESC LIMIT 1;
 IF actor IS NULL OR sid IS NULL THEN RAISE EXCEPTION 'no admin'; END IF;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 PERFORM set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated','session_id',sid)::text,true);
 cards:=public.kadr_read('order_cards',null,200);
 clients:=public.kadr_read('client_cards',null,200);
 actions:=public.kadr_read('today_actions',null,200);
 IF jsonb_array_length(cards)<>(SELECT count(*) FROM kadr_private.orders)
 OR jsonb_array_length(clients)<>(SELECT count(*) FROM kadr_private.clients)
 THEN RAISE EXCEPTION 'mobile model count mismatch'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(cards) c JOIN kadr_private.order_profit_verified f ON f.id=c->>'id'
 WHERE (c->>'agreed_amount')::numeric IS DISTINCT FROM f.agreed_price
 OR (c->>'received_amount')::numeric IS DISTINCT FROM f.received
 OR (c->>'outstanding_amount')::numeric IS DISTINCT FROM f.debt
 OR (c->>'verified_profit')::numeric IS DISTINCT FROM f.actual_profit)
 THEN RAISE EXCEPTION 'order financial view diverges from authoritative views'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(actions) a WHERE nullif(a->>'due_at','') IS NULL)
 THEN RAISE EXCEPTION 'unscheduled event in today actions'; END IF;
 IF (SELECT writes_enabled FROM kadr_private.core_state) IS DISTINCT FROM false THEN RAISE EXCEPTION 'gate unexpectedly open'; END IF;
END $test$;