-- V031: database foundation hardening.
-- Reject deployment if tenant tables lack forced RLS or a tenant policy.
DO $$
DECLARE missing text;
BEGIN
 SELECT string_agg(format('%I.%I',n.nspname,c.relname),', ' ORDER BY n.nspname,c.relname) INTO missing
 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
 WHERE c.relkind IN ('r','p') AND n.nspname NOT IN ('pg_catalog','information_schema')
 AND EXISTS(SELECT 1 FROM pg_attribute a WHERE a.attrelid=c.oid AND a.attname='tenant_id' AND NOT a.attisdropped)
 AND (NOT c.relrowsecurity OR NOT c.relforcerowsecurity OR NOT EXISTS(SELECT 1 FROM pg_policy p WHERE p.polrelid=c.oid AND p.polname='tenant_scope'));
 IF missing IS NOT NULL THEN RAISE EXCEPTION 'Tenant isolation configuration missing: %',missing; END IF;
END $$;
-- Prevent implicit public access to future functions created by migration owner.
ALTER DEFAULT PRIVILEGES REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
-- Restrict public execution of ledger trigger functions.
REVOKE EXECUTE ON FUNCTION finance.guard_journal() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION finance.guard_journal_line() FROM PUBLIC;
-- Explicit indexes supporting relationship lookups.
CREATE INDEX IF NOT EXISTS guardian_link_guardian_lookup ON student.guardian_link(tenant_id,guardian_id);
CREATE INDEX IF NOT EXISTS enrollment_student_history_lookup ON student.enrollment(tenant_id,student_id,starts_on);
CREATE INDEX IF NOT EXISTS journal_line_account_lookup ON finance.journal_line(tenant_id,account_id);
CREATE INDEX IF NOT EXISTS reconciliation_payment_lookup ON finance.reconciliation_item(tenant_id,payment_id);
