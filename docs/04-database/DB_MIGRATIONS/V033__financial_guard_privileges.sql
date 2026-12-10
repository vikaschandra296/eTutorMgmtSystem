-- Dedicated non-login, non-bypass owner for internal financial triggers.
-- Deployment prerequisite: migration administrator can create roles and transfer ownership.
CREATE ROLE etutor_financial_guard_owner NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA finance TO etutor_financial_guard_owner;
GRANT SELECT ON finance.payment,finance.demand,finance.allocation,finance.refund_request,
 finance.scholarship_disbursement,finance.scholarship_fee_credit TO etutor_financial_guard_owner;
GRANT SELECT,INSERT,UPDATE ON finance.transaction_guard TO etutor_financial_guard_owner;
-- Explicit context validation is required before privileged guard writes.
CREATE OR REPLACE FUNCTION finance.lock_financial_mutation() RETURNS trigger
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE t uuid;
BEGIN
 IF TG_OP='UPDATE' AND NEW.tenant_id IS DISTINCT FROM OLD.tenant_id THEN
  RAISE EXCEPTION 'Cannot change financial tenant' USING ERRCODE='23514';
 END IF;
 IF TG_OP='DELETE' THEN t:=OLD.tenant_id; ELSE t:=NEW.tenant_id; END IF;
 IF t IS DISTINCT FROM nullif(current_setting('app.tenant_id',true),'')::uuid THEN
  RAISE EXCEPTION 'Financial tenant context mismatch' USING ERRCODE='42501';
 END IF;
 INSERT INTO finance.transaction_guard(tenant_id,revision) VALUES(t,1)
 ON CONFLICT(tenant_id) DO UPDATE SET revision=finance.transaction_guard.revision+1;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 RETURN NEW;
END $$;
ALTER FUNCTION finance.check_financial_mutation() SECURITY DEFINER;
ALTER FUNCTION finance.validate_financial_totals(uuid) OWNER TO etutor_financial_guard_owner;
ALTER FUNCTION finance.lock_financial_mutation() OWNER TO etutor_financial_guard_owner;
ALTER FUNCTION finance.check_financial_mutation() OWNER TO etutor_financial_guard_owner;
REVOKE CREATE ON SCHEMA finance FROM etutor_financial_guard_owner;
REVOKE ALL ON FUNCTION finance.validate_financial_totals(uuid),finance.lock_financial_mutation(),finance.check_financial_mutation() FROM PUBLIC;
-- Runtime roles receive business-table privileges only, not guard privileges.
