-- V025: certificate issuance and alumni records.
ALTER TABLE student.enrollment ADD UNIQUE(tenant_id,id,student_id);
CREATE TABLE student.certificate_type (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),id uuid NOT NULL,code text NOT NULL CHECK(trim(code)<>''),name text NOT NULL CHECK(trim(name)<>''),active boolean NOT NULL DEFAULT true,
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,code)
);
CREATE TABLE student.certificate_template (
 tenant_id uuid NOT NULL,id uuid NOT NULL,type_id uuid NOT NULL,revision integer NOT NULL CHECK(revision>0),layout jsonb NOT NULL CHECK(jsonb_typeof(layout)='object'),status text NOT NULL DEFAULT 'DRAFT' CHECK(status IN ('DRAFT','APPROVED','RETIRED')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,type_id,revision),UNIQUE(tenant_id,id,type_id),
 FOREIGN KEY(tenant_id,type_id) REFERENCES student.certificate_type(tenant_id,id)
);
CREATE TABLE student.certificate_request (
 tenant_id uuid NOT NULL,id uuid NOT NULL,student_id uuid NOT NULL,enrollment_id uuid NOT NULL,type_id uuid NOT NULL,requested_by uuid NOT NULL,approved_by uuid,status text NOT NULL DEFAULT 'REQUESTED' CHECK(status IN ('REQUESTED','APPROVED','REJECTED','CANCELLED')),reason text,requested_at timestamptz NOT NULL DEFAULT now(),
 CHECK(approved_by IS NULL OR approved_by<>requested_by),CHECK(status<>'APPROVED' OR approved_by IS NOT NULL),CHECK(status<>'REJECTED' OR (reason IS NOT NULL AND trim(reason)<>'')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,id,student_id,type_id),
 FOREIGN KEY(tenant_id,enrollment_id,student_id) REFERENCES student.enrollment(tenant_id,id,student_id),
 FOREIGN KEY(tenant_id,type_id) REFERENCES student.certificate_type(tenant_id,id),
 FOREIGN KEY(tenant_id,requested_by) REFERENCES iam.membership(tenant_id,id),FOREIGN KEY(tenant_id,approved_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE student.certificate_issue (
 tenant_id uuid NOT NULL,id uuid NOT NULL,request_id uuid NOT NULL,student_id uuid NOT NULL,type_id uuid NOT NULL,template_id uuid NOT NULL,certificate_no text NOT NULL CHECK(trim(certificate_no)<>''),revision integer NOT NULL CHECK(revision>0),issued_by uuid NOT NULL,issued_at timestamptz NOT NULL DEFAULT now(),snapshot jsonb NOT NULL CHECK(jsonb_typeof(snapshot)='object'),verification_hash text NOT NULL CHECK(verification_hash ~ '^[0-9a-f]{64}$'),status text NOT NULL DEFAULT 'ISSUED' CHECK(status IN ('ISSUED','REVOKED','SUPERSEDED')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,certificate_no),UNIQUE(tenant_id,request_id,revision),UNIQUE(verification_hash),
 FOREIGN KEY(tenant_id,request_id,student_id,type_id) REFERENCES student.certificate_request(tenant_id,id,student_id,type_id),
 FOREIGN KEY(tenant_id,template_id,type_id) REFERENCES student.certificate_template(tenant_id,id,type_id),
 FOREIGN KEY(tenant_id,issued_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE UNIQUE INDEX certificate_current ON student.certificate_issue(tenant_id,request_id) WHERE status='ISSUED';
CREATE TABLE student.certificate_revocation (
 tenant_id uuid NOT NULL,issue_id uuid NOT NULL,requested_by uuid NOT NULL,approved_by uuid NOT NULL,reason text NOT NULL CHECK(trim(reason)<>''),revoked_at timestamptz NOT NULL DEFAULT now(),
 CHECK(requested_by<>approved_by),PRIMARY KEY(tenant_id,issue_id),
 FOREIGN KEY(tenant_id,issue_id) REFERENCES student.certificate_issue(tenant_id,id),
 FOREIGN KEY(tenant_id,requested_by) REFERENCES iam.membership(tenant_id,id),FOREIGN KEY(tenant_id,approved_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE student.alumni_profile (
 tenant_id uuid NOT NULL,id uuid NOT NULL,student_id uuid NOT NULL,exit_enrollment_id uuid NOT NULL,exit_on date NOT NULL,exit_kind text NOT NULL CHECK(exit_kind IN ('GRADUATED','TRANSFERRED','WITHDRAWN')),contact_opt_in boolean NOT NULL DEFAULT false,consented_at timestamptz,
 CHECK(NOT contact_opt_in OR consented_at IS NOT NULL),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,exit_enrollment_id),UNIQUE(tenant_id,id,student_id),
 FOREIGN KEY(tenant_id,exit_enrollment_id,student_id) REFERENCES student.enrollment(tenant_id,id,student_id)
);
CREATE TABLE student.alumni_contact (
 tenant_id uuid NOT NULL,alumni_id uuid NOT NULL,kind text NOT NULL CHECK(kind IN ('EMAIL','PHONE')),contact_value text NOT NULL CHECK(trim(contact_value)<>''),verified_at timestamptz,
 PRIMARY KEY(tenant_id,alumni_id,kind),FOREIGN KEY(tenant_id,alumni_id) REFERENCES student.alumni_profile(tenant_id,id)
);
CREATE TABLE student.alumni_engagement (
 tenant_id uuid NOT NULL,id uuid NOT NULL,alumni_id uuid NOT NULL,kind text NOT NULL CHECK(kind IN ('MENTORING','EVENT','VOLUNTEERING','OTHER')),occurred_on date NOT NULL,description text NOT NULL CHECK(trim(description)<>''),recorded_by uuid NOT NULL,
 PRIMARY KEY(tenant_id,id),FOREIGN KEY(tenant_id,alumni_id) REFERENCES student.alumni_profile(tenant_id,id),FOREIGN KEY(tenant_id,recorded_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE INDEX certificate_request_status ON student.certificate_request(tenant_id,status,requested_at);
CREATE INDEX alumni_student_history ON student.alumni_profile(tenant_id,student_id,exit_on);
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['student.certificate_type','student.certificate_template','student.certificate_request','student.certificate_issue','student.certificate_revocation','student.alumni_profile','student.alumni_contact','student.alumni_engagement']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
