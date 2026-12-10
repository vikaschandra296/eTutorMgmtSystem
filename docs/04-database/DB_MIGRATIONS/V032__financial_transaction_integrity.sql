-- V032: financial aggregate integrity; correctness-first tenant serialization.
CREATE TABLE finance.transaction_guard (
 tenant_id uuid PRIMARY KEY REFERENCES platform.tenant(id),
 revision bigint NOT NULL DEFAULT 0
);
ALTER TABLE finance.transaction_guard ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.transaction_guard FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON finance.transaction_guard
 USING (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid)
 WITH CHECK (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid);

CREATE FUNCTION finance.validate_financial_totals(t uuid) RETURNS void
 LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog AS $$
BEGIN
 IF EXISTS (
  SELECT 1 FROM finance.payment p
  CROSS JOIN LATERAL (SELECT coalesce(sum(a.amount),0) AS total FROM finance.allocation a WHERE a.tenant_id=t AND a.payment_id=p.id) a
  CROSS JOIN LATERAL (SELECT coalesce(sum(r.amount),0) AS total FROM finance.refund_request r WHERE r.tenant_id=t AND r.payment_id=p.id AND r.status IN ('REQUESTED','APPROVED','SETTLED')) r
  WHERE p.tenant_id=t AND (a.total+r.total>p.amount OR (p.status<>'SETTLED' AND a.total+r.total>0))
 ) THEN RAISE EXCEPTION 'Payment allocation or refund exceeds eligible balance' USING ERRCODE='23514'; END IF;
 IF EXISTS (
  SELECT 1 FROM finance.demand d
  CROSS JOIN LATERAL (SELECT coalesce(sum(a.amount),0) AS total FROM finance.allocation a WHERE a.tenant_id=t AND a.demand_id=d.id) a
  CROSS JOIN LATERAL (SELECT coalesce(sum(c.amount),0) AS total FROM finance.scholarship_fee_credit c WHERE c.tenant_id=t AND c.demand_id=d.id) c
  WHERE d.tenant_id=t AND a.total+c.total>d.amount
 ) THEN RAISE EXCEPTION 'Demand credits exceed demand amount' USING ERRCODE='23514'; END IF;
 IF EXISTS (
  SELECT 1 FROM finance.scholarship_disbursement d
  CROSS JOIN LATERAL (SELECT coalesce(sum(c.amount),0) AS total FROM finance.scholarship_fee_credit c WHERE c.tenant_id=t AND c.disbursement_id=d.id) c
  WHERE d.tenant_id=t AND (c.total>d.amount OR (c.total>0 AND (d.status<>'SETTLED' OR d.method<>'FEE_CREDIT')))
 ) THEN RAISE EXCEPTION 'Scholarship credits exceed eligible disbursement' USING ERRCODE='23514'; END IF;
END $$;

CREATE FUNCTION finance.lock_financial_mutation() RETURNS trigger
 LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog AS $$
DECLARE t uuid;
BEGIN
 IF TG_OP='UPDATE' AND NEW.tenant_id IS DISTINCT FROM OLD.tenant_id THEN
  RAISE EXCEPTION 'Cannot change financial tenant' USING ERRCODE='23514';
 END IF;
 IF TG_OP='DELETE' THEN t:=OLD.tenant_id; ELSE t:=NEW.tenant_id; END IF;
 INSERT INTO finance.transaction_guard(tenant_id,revision) VALUES(t,1)
 ON CONFLICT(tenant_id) DO UPDATE SET revision=finance.transaction_guard.revision+1;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 RETURN NEW;
END $$;

CREATE FUNCTION finance.check_financial_mutation() RETURNS trigger
 LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog AS $$
BEGIN
 IF TG_OP='DELETE' THEN PERFORM finance.validate_financial_totals(OLD.tenant_id);
 ELSE PERFORM finance.validate_financial_totals(NEW.tenant_id); END IF;
 RETURN NULL;
END $$;

-- Block concurrent writes during legacy validation and trigger installation.
LOCK TABLE finance.payment,finance.demand,finance.allocation,finance.refund_request,
 finance.scholarship_disbursement,finance.scholarship_fee_credit IN SHARE ROW EXCLUSIVE MODE;
DO $$
DECLARE t uuid; rel regclass;
BEGIN
 FOR t IN SELECT id FROM platform.tenant LOOP
  PERFORM set_config('app.tenant_id',t::text,true);
  PERFORM finance.validate_financial_totals(t);
 END LOOP;
 FOR rel IN SELECT unnest(ARRAY['finance.payment','finance.demand','finance.allocation',
 'finance.refund_request','finance.scholarship_disbursement','finance.scholarship_fee_credit']::regclass[]) LOOP
  EXECUTE format('CREATE TRIGGER financial_mutation_lock BEFORE INSERT OR UPDATE OR DELETE ON %s FOR EACH ROW EXECUTE FUNCTION finance.lock_financial_mutation()',rel);
  EXECUTE format('CREATE TRIGGER financial_mutation_check AFTER INSERT OR UPDATE OR DELETE ON %s FOR EACH ROW EXECUTE FUNCTION finance.check_financial_mutation()',rel);
 END LOOP;
END $$;
REVOKE ALL ON FUNCTION finance.validate_financial_totals(uuid),finance.lock_financial_mutation(),finance.check_financial_mutation() FROM PUBLIC;
