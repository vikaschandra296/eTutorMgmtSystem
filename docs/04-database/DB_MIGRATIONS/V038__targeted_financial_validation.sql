-- Preserve tenant serialization and the full audit function. Narrow only AFTER checks.
LOCK TABLE finance.payment,finance.demand,finance.allocation,finance.refund_request,
 finance.scholarship_disbursement,finance.scholarship_fee_credit IN SHARE ROW EXCLUSIVE MODE;
DO $$
DECLARE t uuid;
BEGIN
 FOR t IN SELECT id FROM platform.tenant LOOP
  PERFORM set_config('app.tenant_id',t::text,true);
  PERFORM finance.validate_financial_totals(t);
 END LOOP;
END $$;
CREATE FUNCTION finance.validate_affected_financial_totals(t uuid,payments uuid[],demands uuid[],disbursements uuid[]) RETURNS void
 LANGUAGE plpgsql VOLATILE SET search_path=pg_catalog AS $$
BEGIN
 IF EXISTS (
  SELECT 1 FROM finance.payment p
  CROSS JOIN LATERAL (SELECT coalesce(sum(a.amount),0) AS total FROM finance.allocation a WHERE a.tenant_id=t AND a.payment_id=p.id) a
  CROSS JOIN LATERAL (SELECT coalesce(sum(r.amount),0) AS total FROM finance.refund_request r WHERE r.tenant_id=t AND r.payment_id=p.id AND r.status IN ('REQUESTED','APPROVED','SETTLED')) r
  WHERE p.tenant_id=t AND p.id=ANY(payments) AND (a.total+r.total>p.amount OR (p.status<>'SETTLED' AND a.total+r.total>0))
 ) THEN RAISE EXCEPTION 'Payment allocation or refund exceeds eligible balance' USING ERRCODE='23514'; END IF;
 IF EXISTS (
  SELECT 1 FROM finance.demand d
  CROSS JOIN LATERAL (SELECT coalesce(sum(a.amount),0) AS total FROM finance.allocation a WHERE a.tenant_id=t AND a.demand_id=d.id) a
  CROSS JOIN LATERAL (SELECT coalesce(sum(c.amount),0) AS total FROM finance.scholarship_fee_credit c WHERE c.tenant_id=t AND c.demand_id=d.id) c
  WHERE d.tenant_id=t AND d.id=ANY(demands) AND a.total+c.total>d.amount
 ) THEN RAISE EXCEPTION 'Demand credits exceed demand amount' USING ERRCODE='23514'; END IF;
 IF EXISTS (
  SELECT 1 FROM finance.scholarship_disbursement d
  CROSS JOIN LATERAL (SELECT coalesce(sum(c.amount),0) AS total FROM finance.scholarship_fee_credit c WHERE c.tenant_id=t AND c.disbursement_id=d.id) c
  WHERE d.tenant_id=t AND d.id=ANY(disbursements) AND (c.total>d.amount OR (c.total>0 AND (d.status<>'SETTLED' OR d.method<>'FEE_CREDIT')))
 ) THEN RAISE EXCEPTION 'Scholarship credits exceed eligible disbursement' USING ERRCODE='23514'; END IF;
END $$;

REVOKE ALL ON FUNCTION finance.validate_affected_financial_totals(uuid,uuid[],uuid[],uuid[]) FROM PUBLIC;
GRANT CREATE ON SCHEMA finance TO etutor_financial_guard_owner;
ALTER FUNCTION finance.validate_affected_financial_totals(uuid,uuid[],uuid[],uuid[]) OWNER TO etutor_financial_guard_owner;
REVOKE CREATE ON SCHEMA finance FROM etutor_financial_guard_owner;
CREATE OR REPLACE FUNCTION finance.check_financial_mutation() RETURNS trigger
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE t uuid; row_data jsonb; rows_data jsonb[] := ARRAY[]::jsonb[];
 payments uuid[] := ARRAY[]::uuid[]; demands uuid[] := ARRAY[]::uuid[]; disbursements uuid[] := ARRAY[]::uuid[];
BEGIN
 IF TG_OP <> 'INSERT' THEN rows_data:=array_append(rows_data,to_jsonb(OLD)); END IF;
 IF TG_OP <> 'DELETE' THEN rows_data:=array_append(rows_data,to_jsonb(NEW)); END IF;
 FOREACH row_data IN ARRAY rows_data LOOP
  t:=(row_data->>'tenant_id')::uuid;
  IF t IS DISTINCT FROM nullif(current_setting('app.tenant_id',true),'')::uuid THEN
   RAISE EXCEPTION 'Financial tenant context mismatch' USING ERRCODE='42501';
  END IF;
  CASE TG_TABLE_NAME
   WHEN 'payment' THEN payments:=array_append(payments,(row_data->>'id')::uuid);
   WHEN 'demand' THEN demands:=array_append(demands,(row_data->>'id')::uuid);
   WHEN 'allocation' THEN
    payments:=array_append(payments,(row_data->>'payment_id')::uuid);
    demands:=array_append(demands,(row_data->>'demand_id')::uuid);
   WHEN 'refund_request' THEN payments:=array_append(payments,(row_data->>'payment_id')::uuid);
   WHEN 'scholarship_disbursement' THEN disbursements:=array_append(disbursements,(row_data->>'id')::uuid);
   WHEN 'scholarship_fee_credit' THEN
    demands:=array_append(demands,(row_data->>'demand_id')::uuid);
    disbursements:=array_append(disbursements,(row_data->>'disbursement_id')::uuid);
   ELSE RAISE EXCEPTION 'Unexpected financial trigger table';
  END CASE;
 END LOOP;
 PERFORM finance.validate_affected_financial_totals(t,payments,demands,disbursements);
 RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION finance.check_financial_mutation() FROM PUBLIC;
