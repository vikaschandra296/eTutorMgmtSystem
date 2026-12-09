CREATE SCHEMA workflow;
CREATE TABLE workflow.definition (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id), id uuid NOT NULL, code text NOT NULL CHECK(length(trim(code))>0), revision integer NOT NULL CHECK(revision>0), name text NOT NULL CHECK(length(trim(name))>0), status text NOT NULL CHECK(status IN ('DRAFT','PUBLISHED','RETIRED')), PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,code,revision)
);
CREATE TABLE workflow.step (
 tenant_id uuid NOT NULL, definition_id uuid NOT NULL, id uuid NOT NULL, sequence_no integer NOT NULL CHECK(sequence_no>0), name text NOT NULL CHECK(length(trim(name))>0), permission_code text NOT NULL CHECK(length(trim(permission_code))>0), sla_minutes integer CHECK(sla_minutes>0), PRIMARY KEY(tenant_id,definition_id,id), UNIQUE(tenant_id,definition_id,sequence_no), FOREIGN KEY(tenant_id,definition_id) REFERENCES workflow.definition(tenant_id,id)
);
CREATE TABLE workflow.instance (
 tenant_id uuid NOT NULL, id uuid NOT NULL, definition_id uuid NOT NULL, branch_id uuid NOT NULL, resource_type text NOT NULL CHECK(length(trim(resource_type))>0), resource_id uuid NOT NULL, requested_by uuid NOT NULL, idempotency_key text NOT NULL CHECK(length(trim(idempotency_key))>0), status text NOT NULL CHECK(status IN ('OPEN','APPROVED','REJECTED','CANCELLED')), started_at timestamptz NOT NULL DEFAULT now(), closed_at timestamptz, CHECK((status='OPEN')=(closed_at IS NULL)), CHECK(closed_at IS NULL OR closed_at>=started_at), PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,id,definition_id,requested_by), UNIQUE(tenant_id,idempotency_key), FOREIGN KEY(tenant_id,definition_id) REFERENCES workflow.definition(tenant_id,id), FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id), FOREIGN KEY(tenant_id,requested_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE workflow.decision (
 tenant_id uuid NOT NULL, instance_id uuid NOT NULL, definition_id uuid NOT NULL, step_id uuid NOT NULL, requested_by uuid NOT NULL, decided_by uuid NOT NULL, outcome text NOT NULL CHECK(outcome IN ('APPROVED','REJECTED')), reason text, decided_at timestamptz NOT NULL DEFAULT now(), CHECK(decided_by<>requested_by), CHECK(outcome<>'REJECTED' OR coalesce(length(trim(reason)),0)>0), PRIMARY KEY(tenant_id,instance_id,step_id), FOREIGN KEY(tenant_id,instance_id,definition_id,requested_by) REFERENCES workflow.instance(tenant_id,id,definition_id,requested_by), FOREIGN KEY(tenant_id,definition_id,step_id) REFERENCES workflow.step(tenant_id,definition_id,id), FOREIGN KEY(tenant_id,decided_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE workflow.task (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id), id uuid NOT NULL, branch_id uuid NOT NULL, instance_id uuid, title text NOT NULL CHECK(length(trim(title))>0), description text, created_by uuid NOT NULL, priority text NOT NULL CHECK(priority IN ('LOW','NORMAL','HIGH','URGENT')), status text NOT NULL CHECK(status IN ('OPEN','IN_PROGRESS','COMPLETED','CANCELLED')), created_at timestamptz NOT NULL DEFAULT now(), due_at timestamptz, completed_at timestamptz, version bigint NOT NULL DEFAULT 0 CHECK(version>=0), CHECK(due_at IS NULL OR due_at>=created_at), CHECK((status='COMPLETED')=(completed_at IS NOT NULL)), CHECK(completed_at IS NULL OR completed_at>=created_at), PRIMARY KEY(tenant_id,id), FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id), FOREIGN KEY(tenant_id,instance_id) REFERENCES workflow.instance(tenant_id,id), FOREIGN KEY(tenant_id,created_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE workflow.task_assignment (
 tenant_id uuid NOT NULL, task_id uuid NOT NULL, membership_id uuid NOT NULL, assigned_by uuid NOT NULL, assigned_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(tenant_id,task_id,membership_id), FOREIGN KEY(tenant_id,task_id) REFERENCES workflow.task(tenant_id,id), FOREIGN KEY(tenant_id,membership_id) REFERENCES iam.membership(tenant_id,id), FOREIGN KEY(tenant_id,assigned_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE workflow.task_history (
 tenant_id uuid NOT NULL, id uuid NOT NULL, task_id uuid NOT NULL, actor_id uuid NOT NULL, from_status text NOT NULL CHECK(from_status IN ('OPEN','IN_PROGRESS','COMPLETED','CANCELLED')), to_status text NOT NULL CHECK(to_status IN ('OPEN','IN_PROGRESS','COMPLETED','CANCELLED')), occurred_at timestamptz NOT NULL DEFAULT now(), CHECK(from_status<>to_status), PRIMARY KEY(tenant_id,id), FOREIGN KEY(tenant_id,task_id) REFERENCES workflow.task(tenant_id,id), FOREIGN KEY(tenant_id,actor_id) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE workflow.escalation (
 tenant_id uuid NOT NULL, id uuid NOT NULL, task_id uuid NOT NULL, level_no integer NOT NULL CHECK(level_no>0), recipient_id uuid NOT NULL, scheduled_at timestamptz NOT NULL, status text NOT NULL CHECK(status IN ('PENDING','SENT','CANCELLED')), sent_at timestamptz, CHECK((status='SENT')=(sent_at IS NOT NULL)), CHECK(sent_at IS NULL OR sent_at>=scheduled_at), PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,task_id,level_no), FOREIGN KEY(tenant_id,task_id) REFERENCES workflow.task(tenant_id,id), FOREIGN KEY(tenant_id,recipient_id) REFERENCES iam.membership(tenant_id,id)
);
CREATE INDEX workflow_open_tasks ON workflow.task(tenant_id,branch_id,due_at,id) WHERE status IN ('OPEN','IN_PROGRESS');
CREATE INDEX workflow_member_tasks ON workflow.task_assignment(tenant_id,membership_id,task_id);
CREATE INDEX workflow_pending_escalations ON workflow.escalation(tenant_id,scheduled_at,id) WHERE status='PENDING';
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['workflow.definition','workflow.step','workflow.instance','workflow.decision','workflow.task','workflow.task_assignment','workflow.task_history','workflow.escalation']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
REVOKE ALL ON SCHEMA workflow FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA workflow FROM PUBLIC;
