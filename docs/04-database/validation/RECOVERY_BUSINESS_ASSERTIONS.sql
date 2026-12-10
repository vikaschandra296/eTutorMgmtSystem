-- Executed on source before stop (both transactions) and target after PITR
-- using psql variable expected_after (1 on source, 0 on recovered target).
\set ON_ERROR_STOP on
BEGIN;
SELECT set_config('app.tenant_id','00000000-0000-4000-8000-000000000032',true);
DO $$
DECLARE
 t uuid := '00000000-0000-4000-8000-000000000032';
 before_count integer;
 after_count integer;
BEGIN
 SELECT count(*) INTO before_count FROM finance.payment WHERE tenant_id=t
  AND idempotency_key='PITR-WAL-BEFORE' AND amount=125 AND status='SETTLED';
 IF before_count<>1 THEN RAISE EXCEPTION 'Expected pre-target financial transaction not recovered'; END IF;
 SELECT count(*) INTO after_count FROM finance.payment WHERE tenant_id=t
  AND idempotency_key='PITR-WAL-AFTER' AND amount=275 AND status='SETTLED';
 IF after_count<>0 THEN RAISE EXCEPTION 'Post-target financial transaction leaked into PITR'; END IF;
 PERFORM finance.validate_financial_totals(t);
 RAISE NOTICE 'PASS: pre-target business transaction recovered, post-target excluded, finance balance valid';
END $$;
ROLLBACK;
