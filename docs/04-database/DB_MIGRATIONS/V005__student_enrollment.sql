CREATE SCHEMA student;
CREATE TABLE student.person (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id), id uuid NOT NULL,
 student_no text NOT NULL, legal_name text NOT NULL CHECK(length(trim(legal_name))>0),
 birth_date date, version bigint NOT NULL DEFAULT 0,
 PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,student_no)
);
CREATE TABLE student.guardian (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id), id uuid NOT NULL,
 name text NOT NULL CHECK(length(trim(name))>0), email text, phone text,
 PRIMARY KEY(tenant_id,id)
);
CREATE TABLE student.guardian_link (
 tenant_id uuid NOT NULL, student_id uuid NOT NULL, guardian_id uuid NOT NULL,
 relationship text NOT NULL, verified_at timestamptz, revoked_at timestamptz,
 PRIMARY KEY(tenant_id,student_id,guardian_id),
 FOREIGN KEY(tenant_id,student_id) REFERENCES student.person(tenant_id,id),
 FOREIGN KEY(tenant_id,guardian_id) REFERENCES student.guardian(tenant_id,id)
);
CREATE TABLE student.enrollment (
 tenant_id uuid NOT NULL, id uuid NOT NULL, student_id uuid NOT NULL,
 group_id uuid NOT NULL, application_id uuid,
 starts_on date NOT NULL, ends_on date,
 status text NOT NULL CHECK(status IN ('ACTIVE','COMPLETED','WITHDRAWN','TRANSFERRED')),
 version bigint NOT NULL DEFAULT 0,
 CHECK(ends_on IS NULL OR ends_on >= starts_on),
 CHECK((status='ACTIVE' AND ends_on IS NULL) OR (status<>'ACTIVE' AND ends_on IS NOT NULL)),
 PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,application_id),
 FOREIGN KEY(tenant_id,student_id) REFERENCES student.person(tenant_id,id),
 FOREIGN KEY(tenant_id,group_id) REFERENCES academic.learning_group(tenant_id,id),
 FOREIGN KEY(tenant_id,application_id,group_id) REFERENCES admission.application(tenant_id,id,group_id)
);
CREATE UNIQUE INDEX enrollment_active_group ON student.enrollment(tenant_id,student_id,group_id) WHERE status='ACTIVE';
CREATE INDEX enrollment_group ON student.enrollment(tenant_id,group_id,status);
DO $$
DECLARE t regclass;
BEGIN
 FOREACH t IN ARRAY ARRAY['student.person','student.guardian','student.guardian_link','student.enrollment']::regclass[]
 LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
