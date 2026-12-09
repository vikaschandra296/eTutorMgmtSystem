-- V028: enrollment transitions, preserving student identity.
ALTER TABLE student.enrollment ADD UNIQUE(tenant_id,id,student_id,group_id);
CREATE TABLE student.enrollment_transition (
 tenant_id uuid NOT NULL,id uuid NOT NULL,student_id uuid NOT NULL,source_enrollment_id uuid NOT NULL,source_group_id uuid NOT NULL,target_group_id uuid NOT NULL,target_enrollment_id uuid,
 kind text NOT NULL CHECK(kind IN ('PROMOTION','TRANSFER','REPEAT')),effective_on date NOT NULL,requested_by uuid NOT NULL,approved_by uuid,status text NOT NULL DEFAULT 'REQUESTED' CHECK(status IN ('REQUESTED','APPROVED','REJECTED','COMPLETED','CANCELLED')),reason text NOT NULL CHECK(trim(reason)<>''),idempotency_key text NOT NULL CHECK(trim(idempotency_key)<>''),
 CHECK(source_group_id<>target_group_id),CHECK(approved_by IS NULL OR approved_by<>requested_by),CHECK(status NOT IN ('APPROVED','COMPLETED') OR approved_by IS NOT NULL),CHECK((status='COMPLETED')=(target_enrollment_id IS NOT NULL)),CHECK(target_enrollment_id IS NULL OR target_enrollment_id<>source_enrollment_id),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,idempotency_key),UNIQUE(tenant_id,target_enrollment_id),
 FOREIGN KEY(tenant_id,source_enrollment_id,student_id,source_group_id) REFERENCES student.enrollment(tenant_id,id,student_id,group_id),
 FOREIGN KEY(tenant_id,target_enrollment_id,student_id,target_group_id) REFERENCES student.enrollment(tenant_id,id,student_id,group_id),
 FOREIGN KEY(tenant_id,target_group_id) REFERENCES academic.learning_group(tenant_id,id),
 FOREIGN KEY(tenant_id,requested_by) REFERENCES iam.membership(tenant_id,id),FOREIGN KEY(tenant_id,approved_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE UNIQUE INDEX enrollment_transition_open ON student.enrollment_transition(tenant_id,source_enrollment_id) WHERE status IN ('REQUESTED','APPROVED','COMPLETED');
CREATE TABLE student.transition_review (
 tenant_id uuid NOT NULL,id uuid NOT NULL,transition_id uuid NOT NULL,reviewer_id uuid NOT NULL,decision text NOT NULL CHECK(decision IN ('APPROVED','REJECTED')),reason text,reviewed_at timestamptz NOT NULL DEFAULT now(),
 CHECK(decision<>'REJECTED' OR nullif(trim(reason),'') IS NOT NULL),PRIMARY KEY(tenant_id,id),
 FOREIGN KEY(tenant_id,transition_id) REFERENCES student.enrollment_transition(tenant_id,id),FOREIGN KEY(tenant_id,reviewer_id) REFERENCES iam.membership(tenant_id,id)
);
CREATE INDEX enrollment_transition_target ON student.enrollment_transition(tenant_id,target_group_id,status);
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['student.enrollment_transition','student.transition_review']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
