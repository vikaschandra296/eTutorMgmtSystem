-- Evidence: CI #256 and #258; transactional index build blocks concurrent writes.
CREATE INDEX scholarship_credit_tenant_demand_idx ON finance.scholarship_fee_credit (tenant_id, demand_id);
