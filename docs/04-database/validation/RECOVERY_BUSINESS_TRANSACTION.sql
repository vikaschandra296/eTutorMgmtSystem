-- Execute on the WAL source, after the base backup. The second invocation
-- must happen AFTER the named restore point, so only "BEFORE" is recovered.
-- Both rows are independent committed financial payments with idempotency keys.
\set ON_ERROR_STOP on
BEGIN;
SELECT set_config('app.tenant_id','00000000-0000-4000-8000-000000000032',true);
DO $$
DECLARE
 t uuid := '00000000-0000-4000-8000-000000000032';
 fa uuid;
BEGIN
 SELECT account_id INTO STRICT fa FROM finance.payment WHERE tenant_id=t AND idempotency_key='P1';
 INSERT INTO finance.payment(tenant_id,id,account_id,currency,amount,idempotency_key,provider,provider_account,status)
 VALUES(t,gen_random_uuid(),fa,'INR',125,'PITR-WAL-BEFORE','TEST','PITR','SETTLED');
END $$;
COMMIT;
