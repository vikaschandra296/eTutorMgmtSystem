BEGIN;
DO $$
DECLARE t uuid := '00000000-0000-4000-8000-000000000032'; p uuid;
BEGIN
 PERFORM set_config('app.tenant_id',t::text,true);
 SELECT id INTO STRICT p FROM finance.payment WHERE tenant_id=t AND idempotency_key='P1';
 IF (SELECT amount FROM finance.allocation WHERE tenant_id=t AND payment_id=p) IS DISTINCT FROM 800::numeric THEN RAISE EXCEPTION 'Legacy allocation not preserved'; END IF;
 RAISE NOTICE 'PASS: DB-T826 legacy allocation preserved';
 IF (SELECT amount FROM finance.payment WHERE tenant_id=t AND id=p) IS DISTINCT FROM 1000::numeric THEN RAISE EXCEPTION 'Legacy payment not preserved'; END IF;
 RAISE NOTICE 'PASS: DB-T827 legacy payment preserved';
 BEGIN
 UPDATE finance.allocation SET amount=1001 WHERE tenant_id=t AND payment_id=p;
 RAISE EXCEPTION 'Legacy overflow accepted';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T828 upgraded legacy overflow rejected';
 UPDATE finance.allocation SET amount=1000 WHERE tenant_id=t AND payment_id=p;
 IF NOT FOUND THEN RAISE EXCEPTION 'Legacy valid update failed'; END IF;
 RAISE NOTICE 'PASS: DB-T829 upgraded legacy valid update accepted';
END $$;
ROLLBACK;
