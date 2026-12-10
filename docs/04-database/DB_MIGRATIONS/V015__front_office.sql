CREATE SCHEMA frontoffice;
CREATE TABLE frontoffice.visitor (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id), id uuid NOT NULL, name text NOT NULL CHECK(length(trim(name))>0), phone text, organization text, PRIMARY KEY(tenant_id,id)
);
CREATE TABLE frontoffice.visit (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,visitor_id uuid NOT NULL,host_employee_id uuid,purpose text NOT NULL CHECK(length(trim(purpose))>0),checked_in_at timestamptz NOT NULL,checked_out_at timestamptz,
 CHECK(checked_out_at IS NULL OR checked_out_at>checked_in_at),PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,id,branch_id),
 FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id),FOREIGN KEY(tenant_id,visitor_id) REFERENCES frontoffice.visitor(tenant_id,id),FOREIGN KEY(tenant_id,host_employee_id) REFERENCES hr.employee(tenant_id,id)
);
CREATE UNIQUE INDEX frontoffice_open_visit ON frontoffice.visit(tenant_id,visitor_id) WHERE checked_out_at IS NULL;
CREATE TABLE frontoffice.appointment (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,visitor_id uuid NOT NULL,host_employee_id uuid NOT NULL,starts_at timestamptz NOT NULL,ends_at timestamptz NOT NULL CHECK(ends_at>starts_at),purpose text NOT NULL CHECK(length(trim(purpose))>0),
 status text NOT NULL CHECK(status IN ('REQUESTED','CONFIRMED','COMPLETED','CANCELLED','NO_SHOW')),PRIMARY KEY(tenant_id,id),
 FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id),FOREIGN KEY(tenant_id,visitor_id) REFERENCES frontoffice.visitor(tenant_id,id),FOREIGN KEY(tenant_id,host_employee_id) REFERENCES hr.employee(tenant_id,id),
 EXCLUDE USING gist(tenant_id WITH =,host_employee_id WITH =,tstzrange(starts_at,ends_at,'[)') WITH &&) WHERE(status IN ('CONFIRMED','COMPLETED'))
);
CREATE TABLE frontoffice.gate_pass (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,visit_id uuid NOT NULL,pass_no text NOT NULL,issued_by uuid NOT NULL,valid_from timestamptz NOT NULL,valid_until timestamptz NOT NULL CHECK(valid_until>valid_from),
 status text NOT NULL CHECK(status IN ('ISSUED','USED','REVOKED','EXPIRED')),used_at timestamptz,
 CHECK((status='USED')=(used_at IS NOT NULL)),CHECK(used_at IS NULL OR (used_at>=valid_from AND used_at<valid_until)),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,branch_id,pass_no),FOREIGN KEY(tenant_id,visit_id,branch_id) REFERENCES frontoffice.visit(tenant_id,id,branch_id),FOREIGN KEY(tenant_id,issued_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE frontoffice.enquiry (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,contact_name text NOT NULL CHECK(length(trim(contact_name))>0),contact_phone text,subject text NOT NULL CHECK(length(trim(subject))>0),details text NOT NULL,status text NOT NULL CHECK(status IN ('OPEN','IN_PROGRESS','RESOLVED','CLOSED')),created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(tenant_id,id),FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id)
);
CREATE TABLE frontoffice.grievance (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,submitted_by uuid NOT NULL,assigned_to uuid,subject text NOT NULL CHECK(length(trim(subject))>0),details text NOT NULL CHECK(length(trim(details))>0),status text NOT NULL CHECK(status IN ('OPEN','IN_REVIEW','RESOLVED','CLOSED')),resolution text,resolved_at timestamptz,
 CHECK(status NOT IN ('RESOLVED','CLOSED') OR (resolved_at IS NOT NULL AND resolution IS NOT NULL AND length(trim(resolution))>0)),
 PRIMARY KEY(tenant_id,id),FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id),FOREIGN KEY(tenant_id,submitted_by) REFERENCES iam.membership(tenant_id,id),FOREIGN KEY(tenant_id,assigned_to) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE frontoffice.lost_found (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,item_description text NOT NULL CHECK(length(trim(item_description))>0),kind text NOT NULL CHECK(kind IN ('LOST','FOUND')),reported_at timestamptz NOT NULL DEFAULT now(),status text NOT NULL CHECK(status IN ('OPEN','RETURNED','CLOSED')),returned_at timestamptz,recipient_name text,
 CHECK(status<>'RETURNED' OR (returned_at IS NOT NULL AND recipient_name IS NOT NULL AND length(trim(recipient_name))>0)),CHECK(returned_at IS NULL OR returned_at>=reported_at),
 PRIMARY KEY(tenant_id,id),FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id)
);
CREATE TABLE frontoffice.student_incident (
 tenant_id uuid NOT NULL,id uuid NOT NULL,enrollment_id uuid NOT NULL,recorded_by uuid NOT NULL,occurred_at timestamptz NOT NULL,kind text NOT NULL CHECK(kind IN ('DISCIPLINE','RECOGNITION')),description text NOT NULL CHECK(length(trim(description))>0),status text NOT NULL CHECK(status IN ('DRAFT','RECORDED','VOID')),
 PRIMARY KEY(tenant_id,id),FOREIGN KEY(tenant_id,enrollment_id) REFERENCES student.enrollment(tenant_id,id),FOREIGN KEY(tenant_id,recorded_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE INDEX frontoffice_visit_history ON frontoffice.visit(tenant_id,branch_id,checked_in_at);
CREATE INDEX frontoffice_grievance_queue ON frontoffice.grievance(tenant_id,branch_id,status);
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['frontoffice.visitor','frontoffice.visit','frontoffice.appointment','frontoffice.gate_pass','frontoffice.enquiry','frontoffice.grievance','frontoffice.lost_found','frontoffice.student_incident']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
