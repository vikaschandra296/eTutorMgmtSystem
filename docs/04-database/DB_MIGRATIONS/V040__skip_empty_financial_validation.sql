-- Skip irrelevant checks; retain V038 predicates, ownership, ACL and trigger locking.
CREATE OR REPLACE FUNCTION finance.validate_affected_financial_totals(t uuid,payments uuid[],demands uuid[],disbursements uuid[]) RETURNS void
 LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog AS $$
BEGIN
 IF cardinality(payments) > 0 THEN
  IF EXISTS (
   SELECT 1 FROM finance.payment p
   CROSS JOIN LATERAL (SELECT coalesce(sum(a.amount),0) AS total FROM finance.allocation a WHERE a.tenant_id=t AND a.payment_id=p.id) a
   CROSS JOIN LATERAL (SELECT coalesce(sum(r.amount),0) AS total FROM finance.refund_request r WHERE r.tenant_id=t AND r.payment_id=p.id AND r.status IN ('REQUESTED','APPROVED','SETTLED')) r
   WHERE p.tenant_id=t AND p.id=ANY(payments) AND (a.total+r.total>p.amount OR (p.status<>'SETTLED' AND a.total+r.total>0))
  ) THEN RAISE EXCEPTION 'Payment allocation or refund exceeds eligible balance' USING ERRCODE='23514'; END IF;
 END IF;
 IF cardinality(demands) > 0 THEN
  IF EXISTS (
   SELECT 1 FROM finance.demand d
   CROSS JOIN LATERAL (SELECT coalesce(sum(a.amount),0) AS total FROM finance.allocation a WHERE a.tenant_id=t AND a.demand_id=d.id) a
   CROSS JOIN LATERAL (SELECT coalesce(sum(c.amount),0) AS total FROM finance.scholarship_fee_credit c WHERE c.tenant_id=t AND c.demand_id=d.id) c
   WHERE d.tenant_id=t AND d.id=ANY(demands) AND a.total+c.total>d.amount
  ) THEN RAISE EXCEPTION 'Demand credits exceed demand amount' USING ERRCODE='23514'; END IF;
 END IF;
 IF cardinality(disbursements) > 0 THEN
  IF EXISTS (
   SELECT 1 FROM finance.scholarship_disbursement d
   CROSS JOIN LATERAL (SELECT coalesce(sum(c.amount),0) AS total FROM finance.scholarship_fee_credit c WHERE c.tenant_id=t AND c.disbursement_id=d.id) c
   WHERE d.tenant_id=t AND d.id=ANY(disbursements) AND (c.total>d.amount OR (c.total>0 AND (d.status<>'SETTLED' OR d.method<>'FEE_CREDIT')))
  ) THEN RAISE EXCEPTION 'Scholarship credits exceed eligible disbursement' USING ERRCODE='23514'; END IF;
 END IF;
END $$;

