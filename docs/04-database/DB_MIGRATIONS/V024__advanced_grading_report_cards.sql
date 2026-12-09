-- V024: configurable evaluation and report-card foundation.
ALTER TABLE examination.assessment ADD UNIQUE(tenant_id,id,group_id,subject_id);
CREATE TABLE examination.assessment_period (
 tenant_id uuid NOT NULL,id uuid NOT NULL,year_id uuid NOT NULL,code text NOT NULL CHECK(trim(code)<>''),starts_on date NOT NULL,ends_on date NOT NULL CHECK(ends_on>=starts_on),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,year_id,code),FOREIGN KEY(tenant_id,year_id) REFERENCES academic.academic_year(tenant_id,id)
);
CREATE TABLE examination.assessment_category (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),id uuid NOT NULL,code text NOT NULL CHECK(trim(code)<>''),name text NOT NULL CHECK(trim(name)<>''),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,code)
);
CREATE TABLE examination.evaluation_scheme (
 tenant_id uuid NOT NULL,id uuid NOT NULL,group_id uuid NOT NULL,period_id uuid NOT NULL,grading_scheme_id uuid NOT NULL,revision integer NOT NULL CHECK(revision>0),status text NOT NULL DEFAULT 'DRAFT' CHECK(status IN ('DRAFT','APPROVED','RETIRED')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,group_id,period_id,revision),UNIQUE(tenant_id,id,group_id),
 FOREIGN KEY(tenant_id,group_id) REFERENCES academic.learning_group(tenant_id,id),FOREIGN KEY(tenant_id,period_id) REFERENCES examination.assessment_period(tenant_id,id),FOREIGN KEY(tenant_id,grading_scheme_id) REFERENCES examination.grading_scheme(tenant_id,id)
);
CREATE TABLE examination.evaluation_component (
 tenant_id uuid NOT NULL,id uuid NOT NULL,scheme_id uuid NOT NULL,category_id uuid NOT NULL,weight_pct numeric(5,2) NOT NULL CHECK(weight_pct>0 AND weight_pct<=100),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,scheme_id,category_id),UNIQUE(tenant_id,id,scheme_id),
 FOREIGN KEY(tenant_id,scheme_id) REFERENCES examination.evaluation_scheme(tenant_id,id),FOREIGN KEY(tenant_id,category_id) REFERENCES examination.assessment_category(tenant_id,id)
);
CREATE TABLE examination.component_assessment (
 tenant_id uuid NOT NULL,scheme_id uuid NOT NULL,component_id uuid NOT NULL,assessment_id uuid NOT NULL,group_id uuid NOT NULL,subject_id uuid NOT NULL,
 PRIMARY KEY(tenant_id,scheme_id,assessment_id),
 FOREIGN KEY(tenant_id,component_id,scheme_id) REFERENCES examination.evaluation_component(tenant_id,id,scheme_id),
 FOREIGN KEY(tenant_id,scheme_id,group_id) REFERENCES examination.evaluation_scheme(tenant_id,id,group_id),
 FOREIGN KEY(tenant_id,assessment_id,group_id,subject_id) REFERENCES examination.assessment(tenant_id,id,group_id,subject_id)
);
CREATE TABLE examination.co_scholastic_activity (
 tenant_id uuid NOT NULL,id uuid NOT NULL,scheme_id uuid NOT NULL,code text NOT NULL CHECK(trim(code)<>''),name text NOT NULL CHECK(trim(name)<>''),allowed_grades text[] NOT NULL CHECK(cardinality(allowed_grades)>0 AND array_position(allowed_grades,NULL) IS NULL),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,scheme_id,code),UNIQUE(tenant_id,id,scheme_id),
 FOREIGN KEY(tenant_id,scheme_id) REFERENCES examination.evaluation_scheme(tenant_id,id)
);
CREATE TABLE examination.report_card_template (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),id uuid NOT NULL,code text NOT NULL CHECK(trim(code)<>''),revision integer NOT NULL CHECK(revision>0),layout jsonb NOT NULL CHECK(jsonb_typeof(layout)='object'),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,code,revision)
);
CREATE TABLE examination.report_card (
 tenant_id uuid NOT NULL,id uuid NOT NULL,scheme_id uuid NOT NULL,group_id uuid NOT NULL,enrollment_id uuid NOT NULL,template_id uuid NOT NULL,revision integer NOT NULL CHECK(revision>0),created_by uuid NOT NULL,approved_by uuid,status text NOT NULL DEFAULT 'DRAFT' CHECK(status IN ('DRAFT','PUBLISHED','SUPERSEDED')),published_at timestamptz,
 CHECK(approved_by IS NULL OR approved_by<>created_by),CHECK(status='DRAFT' OR (approved_by IS NOT NULL AND published_at IS NOT NULL)),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,scheme_id,enrollment_id,revision),UNIQUE(tenant_id,id,scheme_id),UNIQUE(tenant_id,id,group_id),UNIQUE(tenant_id,id,created_by),
 FOREIGN KEY(tenant_id,scheme_id,group_id) REFERENCES examination.evaluation_scheme(tenant_id,id,group_id),
 FOREIGN KEY(tenant_id,enrollment_id,group_id) REFERENCES student.enrollment(tenant_id,id,group_id),
 FOREIGN KEY(tenant_id,template_id) REFERENCES examination.report_card_template(tenant_id,id),
 FOREIGN KEY(tenant_id,created_by) REFERENCES iam.membership(tenant_id,id),FOREIGN KEY(tenant_id,approved_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE UNIQUE INDEX report_card_current ON examination.report_card(tenant_id,scheme_id,enrollment_id) WHERE status='PUBLISHED';
CREATE TABLE examination.co_scholastic_grade (
 tenant_id uuid NOT NULL,card_id uuid NOT NULL,scheme_id uuid NOT NULL,activity_id uuid NOT NULL,grade text NOT NULL CHECK(trim(grade)<>''),recorded_by uuid NOT NULL,
 PRIMARY KEY(tenant_id,card_id,activity_id),
 FOREIGN KEY(tenant_id,card_id,scheme_id) REFERENCES examination.report_card(tenant_id,id,scheme_id),
 FOREIGN KEY(tenant_id,activity_id,scheme_id) REFERENCES examination.co_scholastic_activity(tenant_id,id,scheme_id),
 FOREIGN KEY(tenant_id,recorded_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE examination.report_card_subject (
 tenant_id uuid NOT NULL,card_id uuid NOT NULL,group_id uuid NOT NULL,subject_id uuid NOT NULL,percentage numeric(5,2) NOT NULL CHECK(percentage BETWEEN 0 AND 100),grade text NOT NULL CHECK(trim(grade)<>''),
 PRIMARY KEY(tenant_id,card_id,subject_id),
 FOREIGN KEY(tenant_id,card_id,group_id) REFERENCES examination.report_card(tenant_id,id,group_id),
 FOREIGN KEY(tenant_id,group_id,subject_id) REFERENCES academic.group_subject(tenant_id,group_id,subject_id)
);
CREATE TABLE examination.report_card_remark (
 tenant_id uuid NOT NULL,id uuid NOT NULL,card_id uuid NOT NULL,author_id uuid NOT NULL,kind text NOT NULL CHECK(kind IN ('TEACHER','PRINCIPAL')),body text NOT NULL CHECK(trim(body)<>''),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,card_id,kind),
 FOREIGN KEY(tenant_id,card_id) REFERENCES examination.report_card(tenant_id,id),FOREIGN KEY(tenant_id,author_id) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE examination.report_card_review (
 tenant_id uuid NOT NULL,id uuid NOT NULL,card_id uuid NOT NULL,creator_id uuid NOT NULL,reviewer_id uuid NOT NULL,decision text NOT NULL CHECK(decision IN ('APPROVED','REJECTED')),reason text,reviewed_at timestamptz NOT NULL DEFAULT now(),
 CHECK(creator_id<>reviewer_id),CHECK(decision<>'REJECTED' OR (reason IS NOT NULL AND trim(reason)<>'')),
 PRIMARY KEY(tenant_id,id),FOREIGN KEY(tenant_id,card_id,creator_id) REFERENCES examination.report_card(tenant_id,id,created_by),FOREIGN KEY(tenant_id,reviewer_id) REFERENCES iam.membership(tenant_id,id)
);
CREATE INDEX report_card_group_status ON examination.report_card(tenant_id,group_id,status);
CREATE INDEX report_card_review_history ON examination.report_card_review(tenant_id,card_id,reviewed_at);
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['examination.assessment_period','examination.assessment_category','examination.evaluation_scheme','examination.evaluation_component','examination.component_assessment','examination.co_scholastic_activity','examination.co_scholastic_grade','examination.report_card_template','examination.report_card','examination.report_card_subject','examination.report_card_remark','examination.report_card_review']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
