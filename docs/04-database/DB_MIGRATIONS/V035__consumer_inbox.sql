CREATE TABLE integration.consumer_inbox (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),
 consumer_name text NOT NULL CHECK(length(consumer_name) BETWEEN 1 AND 128 AND consumer_name=btrim(consumer_name)),
 event_id uuid NOT NULL,
 event_hash bytea NOT NULL CHECK(octet_length(event_hash)=32),
 recorded_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(tenant_id,consumer_name,event_id)
);
ALTER TABLE integration.consumer_inbox ENABLE ROW LEVEL SECURITY;
ALTER TABLE integration.consumer_inbox FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON integration.consumer_inbox USING(tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid) WITH CHECK(tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid);
-- Claim and business effect must share a local transaction.
-- Runtime roles receive SELECT and INSERT only; no UPDATE, DELETE or TRUNCATE.
