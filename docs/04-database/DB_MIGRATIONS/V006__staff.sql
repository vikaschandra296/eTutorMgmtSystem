CREATE SCHEMA hr;
CREATE TABLE hr.department (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id), id uuid NOT NULL, code text NOT NULL, name text NOT NULL,
 PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,code)
);
CREATE TABLE hr.designation (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id), id uuid NOT NULL, code text NOT NULL, name text NOT NULL,
 PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,code)
);
CREATE TABLE hr.employee (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id), id uuid NOT NULL, employee_no text NOT NULL,
 legal_name text NOT NULL CHECK(length(trim(legal_name))>0), membership_id uuid,
 status text NOT NULL CHECK(status IN ('ACTIVE','INACTIVE','TERMINATED')), version bigint NOT NULL DEFAULT 0,
 PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,employee_no), UNIQUE(tenant_id,membership_id),
 FOREIGN KEY(tenant_id,membership_id) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE hr.employment (
 tenant_id uuid NOT NULL, id uuid NOT NULL, employee_id uuid NOT NULL, branch_id uuid NOT NULL,
 department_id uuid NOT NULL, designation_id uuid NOT NULL, starts_on date NOT NULL, ends_on date,
 CHECK(ends_on IS NULL OR ends_on > starts_on),
 PRIMARY KEY(tenant_id,id),
 FOREIGN KEY(tenant_id,employee_id) REFERENCES hr.employee(tenant_id,id),
 FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id),
 FOREIGN KEY(tenant_id,department_id) REFERENCES hr.department(tenant_id,id),
 FOREIGN KEY(tenant_id,designation_id) REFERENCES hr.designation(tenant_id,id),
 EXCLUDE USING gist(tenant_id WITH =,employee_id WITH =,branch_id WITH =,daterange(starts_on,ends_on,'[)') WITH &&)
);
CREATE TABLE hr.qualification (
 tenant_id uuid NOT NULL,id uuid NOT NULL,employee_id uuid NOT NULL, title text NOT NULL, institution_name text, awarded_on date,
 PRIMARY KEY(tenant_id,id), FOREIGN KEY(tenant_id,employee_id) REFERENCES hr.employee(tenant_id,id)
);
CREATE TABLE academic.teacher_assignment (
 tenant_id uuid NOT NULL,id uuid NOT NULL,employee_id uuid NOT NULL,group_id uuid NOT NULL,subject_id uuid NOT NULL,
 starts_on date NOT NULL,ends_on date, weekly_period_limit integer CHECK(weekly_period_limit>0),
 CHECK(ends_on IS NULL OR ends_on>starts_on), PRIMARY KEY(tenant_id,id),
 FOREIGN KEY(tenant_id,employee_id) REFERENCES hr.employee(tenant_id,id),
 FOREIGN KEY(tenant_id,group_id,subject_id) REFERENCES academic.group_subject(tenant_id,group_id,subject_id),
 EXCLUDE USING gist(tenant_id WITH =,employee_id WITH =,group_id WITH =,subject_id WITH =,daterange(starts_on,ends_on,'[)') WITH &&)
);
DO $$ DECLARE t regclass; BEGIN FOREACH t IN ARRAY ARRAY['hr.department','hr.designation','hr.employee','hr.employment','hr.qualification','academic.teacher_assignment']::regclass[] LOOP
EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
END LOOP; END $$;
