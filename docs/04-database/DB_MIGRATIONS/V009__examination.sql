CREATE SCHEMA examination;
CREATE TABLE examination.assessment (
 tenant_id uuid NOT NULL,id uuid NOT NULL,group_id uuid NOT NULL,subject_id uuid NOT NULL,
 name text NOT NULL,max_marks numeric(9,2) NOT NULL CHECK(max_marks>0),
 status text NOT NULL CHECK(status IN ('DRAFT','OPEN','CLOSED')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,id,group_id),
 FOREIGN KEY(tenant_id,group_id,subject_id) REFERENCES academic.group_subject(tenant_id,group_id,subject_id)
);
CREATE TABLE examination.mark (
 tenant_id uuid NOT NULL,assessment_id uuid NOT NULL,enrollment_id uuid NOT NULL,group_id uuid NOT NULL,
 score numeric(9,2),status text NOT NULL CHECK(status IN ('SCORED','ABSENT','EXEMPT')),
 CHECK((status='SCORED' AND score IS NOT NULL AND score>=0) OR (status<>'SCORED' AND score IS NULL)),
 version bigint NOT NULL DEFAULT 0,PRIMARY KEY(tenant_id,assessment_id,enrollment_id),
 FOREIGN KEY(tenant_id,assessment_id,group_id) REFERENCES examination.assessment(tenant_id,id,group_id),
 FOREIGN KEY(tenant_id,enrollment_id,group_id) REFERENCES student.enrollment(tenant_id,id,group_id)
);
CREATE TABLE examination.grading_scheme (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),id uuid NOT NULL,code text NOT NULL,
 revision integer NOT NULL CHECK(revision>0),status text NOT NULL CHECK(status IN ('DRAFT','APPROVED','RETIRED')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,code,revision)
);
CREATE TABLE examination.grade_band (
 tenant_id uuid NOT NULL,scheme_id uuid NOT NULL,id uuid NOT NULL,label text NOT NULL,
 lower_pct numeric(5,2) NOT NULL,upper_pct numeric(5,2) NOT NULL,
 CHECK(lower_pct>=0 AND upper_pct<=100 AND lower_pct<=upper_pct),
 CHECK(lower_pct<upper_pct OR upper_pct=100),
 PRIMARY KEY(tenant_id,id),
 FOREIGN KEY(tenant_id,scheme_id) REFERENCES examination.grading_scheme(tenant_id,id),
 EXCLUDE USING gist(tenant_id WITH =,scheme_id WITH =,numrange(lower_pct,upper_pct,CASE WHEN upper_pct=100 THEN '[]' ELSE '[)' END) WITH &&)
);
CREATE TABLE examination.result_revision (
 tenant_id uuid NOT NULL,id uuid NOT NULL,enrollment_id uuid NOT NULL,scheme_id uuid NOT NULL,
 revision integer NOT NULL CHECK(revision>0),snapshot jsonb NOT NULL,
 status text NOT NULL CHECK(status IN ('DRAFT','PUBLISHED','SUPERSEDED')),
 published_at timestamptz, CHECK(status='DRAFT' OR published_at IS NOT NULL),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,enrollment_id,revision),
 FOREIGN KEY(tenant_id,enrollment_id) REFERENCES student.enrollment(tenant_id,id),
 FOREIGN KEY(tenant_id,scheme_id) REFERENCES examination.grading_scheme(tenant_id,id)
);
CREATE UNIQUE INDEX current_result ON examination.result_revision(tenant_id,enrollment_id) WHERE status='PUBLISHED';
DO $$ DECLARE t regclass; BEGIN FOREACH t IN ARRAY ARRAY['examination.assessment','examination.mark','examination.grading_scheme','examination.grade_band','examination.result_revision']::regclass[] LOOP
EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
END LOOP; END $$;
