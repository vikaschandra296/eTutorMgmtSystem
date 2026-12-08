CREATE SCHEMA academic;
CREATE TABLE academic.academic_year (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id), id uuid NOT NULL,
 code text NOT NULL, starts_on date NOT NULL, ends_on date NOT NULL,
 status text NOT NULL CHECK(status IN ('DRAFT','ACTIVE','CLOSED')),
 CHECK(ends_on >= starts_on), PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,code)
);
CREATE TABLE academic.program (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id), id uuid NOT NULL,
 code text NOT NULL, name text NOT NULL,
 kind text NOT NULL CHECK(kind IN ('SCHOOL','COACHING')),
 PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,code)
);
CREATE TABLE academic.learning_group (
 tenant_id uuid NOT NULL, id uuid NOT NULL, branch_id uuid NOT NULL,
 year_id uuid NOT NULL, program_id uuid NOT NULL, code text NOT NULL,
 capacity integer NOT NULL CHECK(capacity > 0),
 PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,branch_id,year_id,code),
 FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id),
 FOREIGN KEY(tenant_id,year_id) REFERENCES academic.academic_year(tenant_id,id),
 FOREIGN KEY(tenant_id,program_id) REFERENCES academic.program(tenant_id,id)
);
CREATE TABLE academic.subject (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id), id uuid NOT NULL,
 code text NOT NULL, name text NOT NULL,
 PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,code)
);
CREATE TABLE academic.group_subject (
 tenant_id uuid NOT NULL, group_id uuid NOT NULL, subject_id uuid NOT NULL,
 weekly_period_limit integer CHECK(weekly_period_limit > 0),
 PRIMARY KEY(tenant_id,group_id,subject_id),
 FOREIGN KEY(tenant_id,group_id) REFERENCES academic.learning_group(tenant_id,id),
 FOREIGN KEY(tenant_id,subject_id) REFERENCES academic.subject(tenant_id,id)
);
DO $$
DECLARE t regclass;
BEGIN
 FOREACH t IN ARRAY ARRAY['academic.academic_year','academic.program','academic.learning_group','academic.subject','academic.group_subject']::regclass[]
 LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
