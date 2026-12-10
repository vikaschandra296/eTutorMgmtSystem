-- Evidence: workflow #219; refund-only P95 53.455 -> 3.494 ms (PG16),
-- 39.459 -> 3.130 ms (PG18). Match the V032 validator predicate.
CREATE INDEX refund_request_eligible_payment_idx
 ON finance.refund_request(tenant_id,payment_id)
 WHERE status IN ('REQUESTED','APPROVED','SETTLED');
