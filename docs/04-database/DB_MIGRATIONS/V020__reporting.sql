CREATE SCHEMA reporting;
CREATE TABLE reporting.definition (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id), id uuid NOT NULL, code text NOT NULL CHECK(length(trim(code))>0), revision integer NOT NULL CHECK(revision>0), name text NOT NULL CHECK(length(trim(name))>0), handler_key text NOT NULL CHECK(length(trim(handler_key))>0), permission_code text NOT NULL CHECK(length(trim(permission_code))>0), status text NOT NULL CHECK(status IN ('DRAFT','PUBLISHED','RETIRED')), parameter_schema jsonb NOT NULL DEFAULT '{}' CHECK(jsonb_typeof(parameter_schema)='object'), PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,code,revision)
);
CREATE TABLE reporting.schedule (
 tenant_id uuid NOT NULL, id uuid NOT NULL, definition_id uuid NOT NULL, branch_id uuid NOT NULL, created_by uuid NOT NULL, cadence text NOT NULL CHECK(cadence IN ('DAILY','WEEKLY','MONTHLY')), timezone text NOT NULL CHECK(length(trim(timezone))>0), next_run_at timestamptz NOT NULL, enabled boolean NOT NULL DEFAULT false, parameters jsonb NOT NULL DEFAULT '{}' CHECK(jsonb_typeof(parameters)='object'), PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,id,definition_id,branch_id), FOREIGN KEY(tenant_id,definition_id) REFERENCES reporting.definition(tenant_id,id), FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id), FOREIGN KEY(tenant_id,created_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE reporting.run (
 tenant_id uuid NOT NULL, id uuid NOT NULL, definition_id uuid NOT NULL, branch_id uuid NOT NULL, schedule_id uuid, requested_by uuid NOT NULL, idempotency_key text NOT NULL CHECK(length(trim(idempotency_key))>0), parameters jsonb NOT NULL DEFAULT '{}' CHECK(jsonb_typeof(parameters)='object'), status text NOT NULL CHECK(status IN ('QUEUED','RUNNING','SUCCEEDED','FAILED','CANCELLED')), requested_at timestamptz NOT NULL DEFAULT now(), started_at timestamptz, finished_at timestamptz, error_code text, row_count bigint CHECK(row_count>=0), CHECK(started_at IS NULL OR started_at>=requested_at), CHECK(finished_at IS NULL OR finished_at>=coalesce(started_at,requested_at)), CHECK((status IN ('SUCCEEDED','FAILED','CANCELLED'))=(finished_at IS NOT NULL)), CHECK(status NOT IN ('RUNNING','SUCCEEDED') OR started_at IS NOT NULL), CHECK(status<>'SUCCEEDED' OR row_count IS NOT NULL), CHECK(status<>'FAILED' OR coalesce(length(trim(error_code)),0)>0), PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,idempotency_key), FOREIGN KEY(tenant_id,definition_id) REFERENCES reporting.definition(tenant_id,id), FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id), FOREIGN KEY(tenant_id,requested_by) REFERENCES iam.membership(tenant_id,id), FOREIGN KEY(tenant_id,schedule_id,definition_id,branch_id) REFERENCES reporting.schedule(tenant_id,id,definition_id,branch_id)
);
CREATE TABLE reporting.artifact (
 tenant_id uuid NOT NULL, id uuid NOT NULL, run_id uuid NOT NULL, format text NOT NULL CHECK(format IN ('PDF','CSV','XLSX')), object_key text NOT NULL CHECK(length(trim(object_key))>0), size_bytes bigint NOT NULL CHECK(size_bytes>=0), sha256 text NOT NULL CHECK(sha256 ~ '^[0-9a-f]{64}$'), created_at timestamptz NOT NULL DEFAULT now(), expires_at timestamptz NOT NULL CHECK(expires_at>created_at), PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,object_key), UNIQUE(tenant_id,run_id,format), FOREIGN KEY(tenant_id,run_id) REFERENCES reporting.run(tenant_id,id)
);
CREATE TABLE reporting.dashboard (
 tenant_id uuid NOT NULL, id uuid NOT NULL, owner_id uuid NOT NULL, branch_id uuid NOT NULL, name text NOT NULL CHECK(length(trim(name))>0), version bigint NOT NULL DEFAULT 0 CHECK(version>=0), PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,owner_id,branch_id,name), FOREIGN KEY(tenant_id,owner_id) REFERENCES iam.membership(tenant_id,id), FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id)
);
CREATE TABLE reporting.widget (
 tenant_id uuid NOT NULL, id uuid NOT NULL, dashboard_id uuid NOT NULL, definition_id uuid NOT NULL, position integer NOT NULL CHECK(position>=0), kind text NOT NULL CHECK(kind IN ('KPI','TABLE','BAR','LINE','PIE')), parameters jsonb NOT NULL DEFAULT '{}' CHECK(jsonb_typeof(parameters)='object'), PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,dashboard_id,position), FOREIGN KEY(tenant_id,dashboard_id) REFERENCES reporting.dashboard(tenant_id,id), FOREIGN KEY(tenant_id,definition_id) REFERENCES reporting.definition(tenant_id,id)
);
CREATE TABLE reporting.access_log (
 tenant_id uuid NOT NULL, id uuid NOT NULL, artifact_id uuid NOT NULL, actor_id uuid NOT NULL, outcome text NOT NULL CHECK(outcome IN ('ALLOWED','DENIED')), occurred_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(tenant_id,id), FOREIGN KEY(tenant_id,artifact_id) REFERENCES reporting.artifact(tenant_id,id), FOREIGN KEY(tenant_id,actor_id) REFERENCES iam.membership(tenant_id,id)
);
CREATE INDEX reporting_due_schedules ON reporting.schedule(tenant_id,next_run_at,id) WHERE enabled;
CREATE INDEX reporting_queued_runs ON reporting.run(tenant_id,requested_at,id) WHERE status='QUEUED';
CREATE INDEX reporting_expiring_artifacts ON reporting.artifact(tenant_id,expires_at,id);
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['reporting.definition','reporting.schedule','reporting.run','reporting.artifact','reporting.dashboard','reporting.widget','reporting.access_log']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
REVOKE ALL ON SCHEMA reporting FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA reporting FROM PUBLIC;
