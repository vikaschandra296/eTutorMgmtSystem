-- V027 online admission persistence.
ALTER TABLE admission.application ADD UNIQUE(tenant_id,id,branch_id);
CREATE TABLE admission.form_revision (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,code text NOT NULL CHECK(trim(code)<>''),revision integer NOT NULL CHECK(revision>0),definition jsonb NOT NULL CHECK(jsonb_typeof(definition)='object'),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,branch_id,code,revision),UNIQUE(tenant_id,id,branch_id),FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id)
);
CREATE TABLE admission.cycle (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,form_id uuid NOT NULL,opens_at timestamptz NOT NULL,closes_at timestamptz NOT NULL CHECK(closes_at>opens_at),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,id,branch_id),FOREIGN KEY(tenant_id,form_id,branch_id) REFERENCES admission.form_revision(tenant_id,id,branch_id)
);
CREATE TABLE admission.online_submission (
 tenant_id uuid NOT NULL,application_id uuid NOT NULL,branch_id uuid NOT NULL,cycle_id uuid NOT NULL,answers jsonb NOT NULL CHECK(jsonb_typeof(answers)='object'),idempotency_key text NOT NULL CHECK(trim(idempotency_key)<>''),submitted_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(tenant_id,application_id),UNIQUE(tenant_id,idempotency_key),FOREIGN KEY(tenant_id,application_id,branch_id) REFERENCES admission.application(tenant_id,id,branch_id),FOREIGN KEY(tenant_id,cycle_id,branch_id) REFERENCES admission.cycle(tenant_id,id,branch_id)
);
CREATE TABLE admission.application_document (
 tenant_id uuid NOT NULL,id uuid NOT NULL,application_id uuid NOT NULL,kind text NOT NULL CHECK(trim(kind)<>''),revision integer NOT NULL CHECK(revision>0),object_key text NOT NULL CHECK(trim(object_key)<>''),sha256 text NOT NULL CHECK(sha256 ~ '^[0-9a-f]{64}$'),size_bytes bigint NOT NULL CHECK(size_bytes>0),scan_status text NOT NULL DEFAULT 'PENDING' CHECK(scan_status IN ('PENDING','CLEAN','INFECTED','FAILED')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,application_id,kind,revision),UNIQUE(tenant_id,object_key),FOREIGN KEY(tenant_id,application_id) REFERENCES admission.application(tenant_id,id)
);
CREATE TABLE admission.document_review (
 tenant_id uuid NOT NULL,id uuid NOT NULL,document_id uuid NOT NULL,reviewer_id uuid NOT NULL,decision text NOT NULL CHECK(decision IN ('ACCEPTED','REJECTED')),reason text,reviewed_at timestamptz NOT NULL DEFAULT now(),
 CHECK(decision<>'REJECTED' OR nullif(trim(reason),'') IS NOT NULL),PRIMARY KEY(tenant_id,id),FOREIGN KEY(tenant_id,document_id) REFERENCES admission.application_document(tenant_id,id),FOREIGN KEY(tenant_id,reviewer_id) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE admission.selection_session (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,kind text NOT NULL CHECK(kind IN ('ENTRANCE_TEST','INTERVIEW')),starts_at timestamptz NOT NULL,ends_at timestamptz NOT NULL CHECK(ends_at>starts_at),capacity integer NOT NULL CHECK(capacity>0),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,id,branch_id),FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id)
);
CREATE TABLE admission.selection_booking (
 tenant_id uuid NOT NULL,session_id uuid NOT NULL,application_id uuid NOT NULL,branch_id uuid NOT NULL,status text NOT NULL CHECK(status IN ('BOOKED','ATTENDED','ABSENT','CANCELLED')),score numeric(5,2) CHECK(score BETWEEN 0 AND 100),
 PRIMARY KEY(tenant_id,session_id,application_id),FOREIGN KEY(tenant_id,session_id,branch_id) REFERENCES admission.selection_session(tenant_id,id,branch_id),FOREIGN KEY(tenant_id,application_id,branch_id) REFERENCES admission.application(tenant_id,id,branch_id)
);
CREATE TABLE admission.status_history (
 tenant_id uuid NOT NULL,id uuid NOT NULL,application_id uuid NOT NULL,actor_id uuid NOT NULL,from_status text NOT NULL,to_status text NOT NULL,changed_at timestamptz NOT NULL DEFAULT now(),CHECK(from_status<>to_status),
 PRIMARY KEY(tenant_id,id),FOREIGN KEY(tenant_id,application_id) REFERENCES admission.application(tenant_id,id),FOREIGN KEY(tenant_id,actor_id) REFERENCES iam.membership(tenant_id,id)
);
CREATE INDEX admission_document_lookup ON admission.application_document(tenant_id,application_id,kind);
CREATE INDEX admission_session_schedule ON admission.selection_session(tenant_id,branch_id,starts_at);
CREATE INDEX admission_history_lookup ON admission.status_history(tenant_id,application_id,changed_at);
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['admission.form_revision','admission.cycle','admission.online_submission','admission.application_document','admission.document_review','admission.selection_session','admission.selection_booking','admission.status_history']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
