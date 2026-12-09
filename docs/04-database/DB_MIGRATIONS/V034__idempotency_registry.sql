CREATE TABLE integration.idempotency_request (
 tenant_id uuid NOT NULL,
 actor_id uuid NOT NULL,
 operation text NOT NULL CHECK(length(operation) BETWEEN 1 AND 128 AND operation=btrim(operation)),
 idempotency_key text NOT NULL CHECK(length(idempotency_key) BETWEEN 1 AND 128 AND idempotency_key=btrim(idempotency_key)),
 request_hash bytea NOT NULL CHECK(octet_length(request_hash)=32),
 status text NOT NULL DEFAULT 'IN_PROGRESS' CHECK(status IN ('IN_PROGRESS','UNKNOWN','COMPLETED')),
 resource_id uuid,
 response_status integer,
 created_at timestamptz NOT NULL DEFAULT now(),
 completed_at timestamptz,
 PRIMARY KEY(tenant_id,actor_id,operation,idempotency_key),
 FOREIGN KEY(tenant_id,actor_id) REFERENCES iam.membership(tenant_id,id),
 CHECK((status='COMPLETED' AND completed_at IS NOT NULL AND response_status IS NOT NULL AND response_status BETWEEN 200 AND 299 AND completed_at>=created_at) OR
 (status IN ('IN_PROGRESS','UNKNOWN') AND completed_at IS NULL AND response_status IS NULL AND resource_id IS NULL))
);
ALTER TABLE integration.idempotency_request ENABLE ROW LEVEL SECURITY;
ALTER TABLE integration.idempotency_request FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON integration.idempotency_request USING(tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid) WITH CHECK(tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid);
CREATE FUNCTION integration.guard_idempotency_request() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
 IF TG_OP='INSERT' THEN
  IF NEW.status<>'IN_PROGRESS' THEN RAISE EXCEPTION 'Initial request must be in progress' USING ERRCODE='23514'; END IF;
  RETURN NEW;
 END IF;
 IF OLD.status='COMPLETED' OR ROW(NEW.tenant_id,NEW.actor_id,NEW.operation,NEW.idempotency_key,NEW.request_hash,NEW.created_at) IS DISTINCT FROM ROW(OLD.tenant_id,OLD.actor_id,OLD.operation,OLD.idempotency_key,OLD.request_hash,OLD.created_at) OR (OLD.status='UNKNOWN' AND NEW.status='IN_PROGRESS') THEN
  RAISE EXCEPTION 'Invalid idempotency mutation' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER guard_idempotency_request BEFORE INSERT OR UPDATE ON integration.idempotency_request FOR EACH ROW EXECUTE FUNCTION integration.guard_idempotency_request();
REVOKE ALL ON FUNCTION integration.guard_idempotency_request() FROM PUBLIC;
-- Runtime roles must not receive DELETE, TRUNCATE or DDL privileges.
-- UNKNOWN completion requires authorized reconciliation at the service layer.
