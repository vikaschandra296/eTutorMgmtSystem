CREATE SCHEMA admission;
CREATE TABLE admission.enquiry (
 tenant_id uuid NOT NULL, id uuid NOT NULL, branch_id uuid NOT NULL,
 applicant_name text NOT NULL CHECK(length(trim(applicant_name))>0),
 contact_phone text, contact_email text,
 status text NOT NULL CHECK(status IN ('NEW','CONTACTED','CONVERTED','CLOSED')),
 created_at timestamptz NOT NULL DEFAULT now(), version bigint NOT NULL DEFAULT 0,
 PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,id,branch_id),
 FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id)
);
CREATE TABLE admission.follow_up (
 tenant_id uuid NOT NULL, id uuid NOT NULL, enquiry_id uuid NOT NULL,
 due_at timestamptz NOT NULL, completed_at timestamptz, notes text,
 PRIMARY KEY(tenant_id,id),
 FOREIGN KEY(tenant_id,enquiry_id) REFERENCES admission.enquiry(tenant_id,id)
);
ALTER TABLE academic.learning_group ADD UNIQUE(tenant_id,id,branch_id);
CREATE TABLE admission.application (
 tenant_id uuid NOT NULL, id uuid NOT NULL, branch_id uuid NOT NULL,
 enquiry_id uuid, group_id uuid NOT NULL, application_no text NOT NULL,
 applicant_name text NOT NULL CHECK(length(trim(applicant_name))>0),
 birth_date date, status text NOT NULL CHECK(status IN ('DRAFT','SUBMITTED','REVIEW','APPROVED','REJECTED','ENROLLING','ENROLLED','WITHDRAWN')),
 version bigint NOT NULL DEFAULT 0, created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,application_no),
 UNIQUE(tenant_id,id,group_id),
 FOREIGN KEY(tenant_id,enquiry_id,branch_id) REFERENCES admission.enquiry(tenant_id,id,branch_id),
 FOREIGN KEY(tenant_id,group_id,branch_id) REFERENCES academic.learning_group(tenant_id,id,branch_id)
);
CREATE TABLE admission.seat_reservation (
 tenant_id uuid NOT NULL, application_id uuid NOT NULL, group_id uuid NOT NULL,
 status text NOT NULL CHECK(status IN ('HELD','COMMITTED','RELEASED')),
 expires_at timestamptz NOT NULL,
 PRIMARY KEY(tenant_id,application_id),
 FOREIGN KEY(tenant_id,application_id,group_id) REFERENCES admission.application(tenant_id,id,group_id)
);
CREATE INDEX reservation_group ON admission.seat_reservation(tenant_id,group_id,status);
DO $$
DECLARE t regclass;
BEGIN
 FOREACH t IN ARRAY ARRAY['admission.enquiry','admission.follow_up','admission.application','admission.seat_reservation']::regclass[]
 LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
