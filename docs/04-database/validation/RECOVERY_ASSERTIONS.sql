BEGIN;
DO $$
DECLARE t uuid; p uuid;
BEGIN
 FOREACH t IN ARRAY ARRAY['00000000-0000-4000-8000-000000000032'::uuid,'00000000-0000-4000-8000-000000000042'::uuid] LOOP
  PERFORM set_config('app.tenant_id',t::text,true);
  SELECT id INTO STRICT p FROM finance.payment WHERE tenant_id=t AND idempotency_key='P1';
  IF (SELECT amount FROM finance.payment WHERE tenant_id=t AND id=p) IS DISTINCT FROM 1000::numeric OR
     (SELECT amount FROM finance.allocation WHERE tenant_id=t AND payment_id=p) IS DISTINCT FROM 800::numeric THEN
   RAISE EXCEPTION 'Recovered financial values incorrect';
  END IF;
  PERFORM finance.validate_financial_totals(t);
  BEGIN
   UPDATE finance.allocation SET amount=1001 WHERE tenant_id=t AND payment_id=p;
   RAISE EXCEPTION 'Recovered financial guard failed';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
 END LOOP;
END $$;
CREATE ROLE etutor_recovery_probe NOLOGIN NOSUPERUSER NOBYPASSRLS;
GRANT USAGE ON SCHEMA institution,finance TO etutor_recovery_probe;
GRANT SELECT ON institution.branch,finance.payment TO etutor_recovery_probe;
SET LOCAL ROLE etutor_recovery_probe;
DO $$
DECLARE t uuid;
BEGIN
 PERFORM set_config('app.tenant_id','',true);
 IF EXISTS(SELECT 1 FROM finance.payment) OR EXISTS(SELECT 1 FROM institution.branch) THEN RAISE EXCEPTION 'Missing tenant context leaked recovered data'; END IF;
 FOREACH t IN ARRAY ARRAY['00000000-0000-4000-8000-000000000032'::uuid,'00000000-0000-4000-8000-000000000042'::uuid] LOOP
  PERFORM set_config('app.tenant_id',t::text,true);
 RAISE NOTICE 'RECOVERY RLS DEBUG tenant=% count_payments=% branches=% other_payments=% other_branches=%',
 t, (SELECT count(*) FROM finance.payment), (SELECT count(*) FROM institution.branch),
 (SELECT count(*) FROM finance.payment WHERE tenant_id<>t),
 (SELECT count(*) FROM institution.branch WHERE tenant_id<>t);
  IF (SELECT count(*) FROM finance.payment)<2 OR
      (SELECT count(*) FROM institution.branch)<>1 OR EXISTS(SELECT 1 FROM finance.payment WHERE tenant_id<>t) OR EXISTS(SELECT 1 FROM institution.branch WHERE tenant_id<>t) THEN RAISE EXCEPTION 'Recovered tenant isolation failed'; END IF;
 END LOOP;
END $$;
RESET ROLE;
ROLLBACK;
