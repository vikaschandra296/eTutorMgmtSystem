DO $$
BEGIN
 IF to_regclass('finance.transaction_guard') IS NOT NULL OR to_regprocedure('finance.validate_financial_totals(uuid)') IS NOT NULL OR to_regprocedure('finance.lock_financial_mutation()') IS NOT NULL OR to_regprocedure('finance.check_financial_mutation()') IS NOT NULL OR EXISTS(SELECT 1 FROM pg_trigger WHERE tgname IN ('financial_mutation_lock','financial_mutation_check')) THEN
  RAISE EXCEPTION 'Failed migration left partial schema';
 END IF;
 RAISE NOTICE 'PASS: DB-T831 failed migration schema rolled back';
 IF (SELECT amount FROM finance.allocation WHERE tenant_id='00000000-0000-4000-8000-000000000032') IS DISTINCT FROM 1001::numeric THEN
  RAISE EXCEPTION 'Failed migration modified legacy data';
 END IF;
 RAISE NOTICE 'PASS: DB-T832 failed migration preserved legacy data';
END $$;
