-- Workflow #244: 8-worker throughput improved 2.94-4.54x.
-- Transactional build; schedule a maintenance window for existing large tables.
CREATE INDEX allocation_tenant_demand_idx ON finance.allocation(tenant_id,demand_id);
