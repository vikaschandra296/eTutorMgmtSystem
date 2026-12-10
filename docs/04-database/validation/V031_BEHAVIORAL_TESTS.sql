BEGIN;
DO $$
DECLARE missing text;
BEGIN
 SELECT string_agg(format('%I.%I',n.nspname,c.relname),', ') INTO missing
 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
 WHERE c.relkind IN ('r','p') AND n.nspname NOT IN ('pg_catalog','information_schema')
 AND EXISTS(SELECT 1 FROM pg_attribute a WHERE a.attrelid=c.oid AND a.attname='tenant_id' AND NOT a.attisdropped)
 AND (NOT c.relrowsecurity OR NOT c.relforcerowsecurity OR NOT EXISTS(SELECT 1 FROM pg_policy p WHERE p.polrelid=c.oid AND p.polname='tenant_scope'));
 IF missing IS NOT NULL THEN RAISE EXCEPTION 'FAIL DB-T655: %',missing; END IF;
 RAISE NOTICE 'PASS: DB-T655 tenant table RLS configuration';
 IF EXISTS(SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE p.oid IN ('finance.guard_journal()'::regprocedure,'finance.guard_journal_line()'::regprocedure) AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN RAISE EXCEPTION 'FAIL DB-T656: public ledger function execution'; END IF;
 RAISE NOTICE 'PASS: DB-T656 public ledger execution revoked';
 IF (SELECT count(*) FROM pg_indexes WHERE (schemaname,indexname) IN (('student','guardian_link_guardian_lookup'),('student','enrollment_student_history_lookup'),('finance','journal_line_account_lookup'),('finance','reconciliation_payment_lookup')))<>4 THEN RAISE EXCEPTION 'FAIL DB-T657: missing lookup indexes'; END IF;
 RAISE NOTICE 'PASS: DB-T657 lookup indexes';
END $$;
ROLLBACK;
