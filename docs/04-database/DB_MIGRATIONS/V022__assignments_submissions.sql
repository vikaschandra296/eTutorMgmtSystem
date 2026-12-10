-- V022: assignments, submissions and evaluation foundation
ALTER TABLE student.enrollment ADD CONSTRAINT enrollment_group_reference UNIQUE(tenant_id,id,group_id);
CREATE TABLE academic.assignment (
 tenant_id uuid NOT NULL,id uuid NOT NULL,group_id uuid NOT NULL,subject_id uuid NOT NULL,teacher_assignment_id uuid NOT NULL,created_by uuid NOT NULL,
 code text NOT NULL CHECK(trim(code)<>''),title text NOT NULL CHECK(trim(title)<>''),instructions text NOT NULL CHECK(trim(instructions)<>''),kind text NOT NULL CHECK(kind IN ('HOMEWORK','CLASSWORK','PROJECT')),
 opens_at timestamptz NOT NULL,due_at timestamptz NOT NULL,max_marks numeric(10,2) NOT NULL CHECK(max_marks>0),allow_late boolean NOT NULL DEFAULT false,
 status text NOT NULL DEFAULT 'DRAFT' CHECK(status IN ('DRAFT','PUBLISHED','CLOSED','CANCELLED')),published_at timestamptz,
 CHECK(due_at>opens_at),CHECK(status NOT IN ('PUBLISHED','CLOSED') OR published_at IS NOT NULL),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,group_id,subject_id,code),UNIQUE(tenant_id,id,group_id),UNIQUE(tenant_id,id,max_marks),
 FOREIGN KEY(tenant_id,teacher_assignment_id,group_id,subject_id) REFERENCES academic.teacher_assignment(tenant_id,id,group_id,subject_id),
 FOREIGN KEY(tenant_id,created_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE academic.assignment_attachment (
 tenant_id uuid NOT NULL,id uuid NOT NULL,assignment_id uuid NOT NULL,object_key text NOT NULL CHECK(trim(object_key)<>''),file_name text NOT NULL CHECK(trim(file_name)<>''),size_bytes bigint NOT NULL CHECK(size_bytes>0),sha256 text NOT NULL CHECK(sha256 ~ '^[0-9a-f]{64}$'),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,assignment_id,object_key),
 FOREIGN KEY(tenant_id,assignment_id) REFERENCES academic.assignment(tenant_id,id)
);
CREATE TABLE academic.assignment_recipient (
 tenant_id uuid NOT NULL,assignment_id uuid NOT NULL,enrollment_id uuid NOT NULL,group_id uuid NOT NULL,allocated_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(tenant_id,assignment_id,enrollment_id),
 FOREIGN KEY(tenant_id,assignment_id,group_id) REFERENCES academic.assignment(tenant_id,id,group_id),
 FOREIGN KEY(tenant_id,enrollment_id,group_id) REFERENCES student.enrollment(tenant_id,id,group_id)
);
CREATE TABLE academic.assignment_submission (
 tenant_id uuid NOT NULL,id uuid NOT NULL,assignment_id uuid NOT NULL,enrollment_id uuid NOT NULL,revision integer NOT NULL CHECK(revision>0),body text,submitted_at timestamptz,
 status text NOT NULL DEFAULT 'DRAFT' CHECK(status IN ('DRAFT','SUBMITTED','RETURNED','EVALUATED')),
 CHECK(status='DRAFT' OR submitted_at IS NOT NULL),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,assignment_id,enrollment_id,revision),UNIQUE(tenant_id,id,assignment_id),
 FOREIGN KEY(tenant_id,assignment_id,enrollment_id) REFERENCES academic.assignment_recipient(tenant_id,assignment_id,enrollment_id)
);
CREATE TABLE academic.submission_attachment (
 tenant_id uuid NOT NULL,id uuid NOT NULL,submission_id uuid NOT NULL,object_key text NOT NULL CHECK(trim(object_key)<>''),file_name text NOT NULL CHECK(trim(file_name)<>''),size_bytes bigint NOT NULL CHECK(size_bytes>0),sha256 text NOT NULL CHECK(sha256 ~ '^[0-9a-f]{64}$'),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,submission_id,object_key),
 FOREIGN KEY(tenant_id,submission_id) REFERENCES academic.assignment_submission(tenant_id,id)
);
CREATE TABLE academic.assignment_evaluation (
 tenant_id uuid NOT NULL,id uuid NOT NULL,submission_id uuid NOT NULL,assignment_id uuid NOT NULL,evaluator_id uuid NOT NULL,max_marks numeric(10,2) NOT NULL,marks numeric(10,2) NOT NULL CHECK(marks>=0 AND marks<=max_marks),feedback text,
 status text NOT NULL DEFAULT 'DRAFT' CHECK(status IN ('DRAFT','PUBLISHED')),published_at timestamptz,
 CHECK(status<>'PUBLISHED' OR published_at IS NOT NULL),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,submission_id),UNIQUE(tenant_id,id,assignment_id),
 FOREIGN KEY(tenant_id,submission_id,assignment_id) REFERENCES academic.assignment_submission(tenant_id,id,assignment_id),
 FOREIGN KEY(tenant_id,assignment_id,max_marks) REFERENCES academic.assignment(tenant_id,id,max_marks),
 FOREIGN KEY(tenant_id,evaluator_id) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE academic.assignment_rubric (
 tenant_id uuid NOT NULL,id uuid NOT NULL,assignment_id uuid NOT NULL,sequence_no integer NOT NULL CHECK(sequence_no>0),criterion text NOT NULL CHECK(trim(criterion)<>''),max_marks numeric(10,2) NOT NULL CHECK(max_marks>0),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,assignment_id,sequence_no),UNIQUE(tenant_id,id,assignment_id,max_marks),
 FOREIGN KEY(tenant_id,assignment_id) REFERENCES academic.assignment(tenant_id,id)
);
CREATE TABLE academic.rubric_score (
 tenant_id uuid NOT NULL,evaluation_id uuid NOT NULL,rubric_id uuid NOT NULL,assignment_id uuid NOT NULL,max_marks numeric(10,2) NOT NULL,marks numeric(10,2) NOT NULL CHECK(marks>=0 AND marks<=max_marks),
 PRIMARY KEY(tenant_id,evaluation_id,rubric_id),
 FOREIGN KEY(tenant_id,evaluation_id,assignment_id) REFERENCES academic.assignment_evaluation(tenant_id,id,assignment_id),
 FOREIGN KEY(tenant_id,rubric_id,assignment_id,max_marks) REFERENCES academic.assignment_rubric(tenant_id,id,assignment_id,max_marks)
);
CREATE INDEX assignment_group_due ON academic.assignment(tenant_id,group_id,due_at);
CREATE INDEX assignment_recipient_enrollment ON academic.assignment_recipient(tenant_id,enrollment_id);
CREATE INDEX assignment_submission_status ON academic.assignment_submission(tenant_id,assignment_id,status);
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['academic.assignment','academic.assignment_attachment','academic.assignment_recipient','academic.assignment_submission','academic.submission_attachment','academic.assignment_evaluation','academic.assignment_rubric','academic.rubric_score']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
-- Pending hardening: temporal eligibility, late policy, lifecycle, immutable published
-- content, rubric totals, revision sequencing, actor authorization and secure object storage.
