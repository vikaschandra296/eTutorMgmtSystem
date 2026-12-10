-- V021: versioned syllabus and lesson planning
CREATE TABLE academic.syllabus (
 tenant_id uuid NOT NULL,id uuid NOT NULL,subject_id uuid NOT NULL,code text NOT NULL CHECK(trim(code)<>''),revision integer NOT NULL CHECK(revision>0),title text NOT NULL CHECK(trim(title)<>''),status text NOT NULL DEFAULT 'DRAFT' CHECK(status IN ('DRAFT','PUBLISHED','RETIRED')),
 PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,subject_id,code,revision), UNIQUE(tenant_id,id,subject_id),
 FOREIGN KEY(tenant_id,subject_id) REFERENCES academic.subject(tenant_id,id)
);
CREATE TABLE academic.syllabus_unit (
 tenant_id uuid NOT NULL,id uuid NOT NULL,syllabus_id uuid NOT NULL,sequence_no integer NOT NULL CHECK(sequence_no>0),title text NOT NULL CHECK(trim(title)<>''),
 PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,syllabus_id,sequence_no), UNIQUE(tenant_id,id,syllabus_id),
 FOREIGN KEY(tenant_id,syllabus_id) REFERENCES academic.syllabus(tenant_id,id)
);
CREATE TABLE academic.syllabus_topic (
 tenant_id uuid NOT NULL,id uuid NOT NULL,syllabus_id uuid NOT NULL,unit_id uuid NOT NULL,sequence_no integer NOT NULL CHECK(sequence_no>0),title text NOT NULL CHECK(trim(title)<>''),
 PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,unit_id,sequence_no), UNIQUE(tenant_id,id,syllabus_id),
 FOREIGN KEY(tenant_id,unit_id,syllabus_id) REFERENCES academic.syllabus_unit(tenant_id,id,syllabus_id)
);
CREATE TABLE academic.syllabus_assignment (
 tenant_id uuid NOT NULL,id uuid NOT NULL,syllabus_id uuid NOT NULL,group_id uuid NOT NULL,subject_id uuid NOT NULL,
 PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,group_id,subject_id,syllabus_id), UNIQUE(tenant_id,id,syllabus_id,group_id,subject_id),
 FOREIGN KEY(tenant_id,syllabus_id,subject_id) REFERENCES academic.syllabus(tenant_id,id,subject_id),
 FOREIGN KEY(tenant_id,group_id,subject_id) REFERENCES academic.group_subject(tenant_id,group_id,subject_id)
);
ALTER TABLE academic.teacher_assignment ADD UNIQUE(tenant_id,id,group_id,subject_id);
CREATE TABLE academic.lesson_plan (
 tenant_id uuid NOT NULL,id uuid NOT NULL,assignment_id uuid NOT NULL,syllabus_id uuid NOT NULL,group_id uuid NOT NULL,subject_id uuid NOT NULL,teacher_assignment_id uuid NOT NULL,
 planned_on date NOT NULL,planned_minutes integer NOT NULL CHECK(planned_minutes>0),title text NOT NULL CHECK(trim(title)<>''),objectives text NOT NULL CHECK(trim(objectives)<>''),created_by uuid NOT NULL,
 status text NOT NULL DEFAULT 'DRAFT' CHECK(status IN ('DRAFT','SUBMITTED','APPROVED','REJECTED','DELIVERED')),
 PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,id,syllabus_id), UNIQUE(tenant_id,id,created_by),
 FOREIGN KEY(tenant_id,assignment_id,syllabus_id,group_id,subject_id) REFERENCES academic.syllabus_assignment(tenant_id,id,syllabus_id,group_id,subject_id),
 FOREIGN KEY(tenant_id,teacher_assignment_id,group_id,subject_id) REFERENCES academic.teacher_assignment(tenant_id,id,group_id,subject_id),
 FOREIGN KEY(tenant_id,created_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE academic.lesson_plan_topic (
 tenant_id uuid NOT NULL,plan_id uuid NOT NULL,syllabus_id uuid NOT NULL,topic_id uuid NOT NULL,
 PRIMARY KEY(tenant_id,plan_id,topic_id),
 FOREIGN KEY(tenant_id,plan_id,syllabus_id) REFERENCES academic.lesson_plan(tenant_id,id,syllabus_id),
 FOREIGN KEY(tenant_id,topic_id,syllabus_id) REFERENCES academic.syllabus_topic(tenant_id,id,syllabus_id)
);
CREATE TABLE academic.lesson_delivery (
 tenant_id uuid NOT NULL,id uuid NOT NULL,plan_id uuid NOT NULL,topic_id uuid NOT NULL,delivered_on date NOT NULL,actual_minutes integer NOT NULL CHECK(actual_minutes>0),coverage_percent numeric(5,2) NOT NULL CHECK(coverage_percent BETWEEN 0 AND 100),notes text,
 PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,plan_id,topic_id,delivered_on),
 FOREIGN KEY(tenant_id,plan_id,topic_id) REFERENCES academic.lesson_plan_topic(tenant_id,plan_id,topic_id)
);
CREATE TABLE academic.lesson_review (
 tenant_id uuid NOT NULL,id uuid NOT NULL,plan_id uuid NOT NULL,created_by uuid NOT NULL,reviewer_id uuid NOT NULL,decision text NOT NULL CHECK(decision IN ('APPROVED','REJECTED')),reason text,reviewed_at timestamptz NOT NULL DEFAULT now(),
 CHECK(created_by<>reviewer_id), CHECK(decision<>'REJECTED' OR nullif(trim(reason),'') IS NOT NULL),
 PRIMARY KEY(tenant_id,id),
 FOREIGN KEY(tenant_id,plan_id,created_by) REFERENCES academic.lesson_plan(tenant_id,id,created_by),
 FOREIGN KEY(tenant_id,reviewer_id) REFERENCES iam.membership(tenant_id,id)
);
CREATE INDEX lesson_plan_group_date ON academic.lesson_plan(tenant_id,group_id,planned_on);
CREATE INDEX lesson_plan_teacher_date ON academic.lesson_plan(tenant_id,teacher_assignment_id,planned_on);
CREATE INDEX lesson_review_plan ON academic.lesson_review(tenant_id,plan_id,reviewed_at);
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['academic.syllabus','academic.syllabus_unit','academic.syllabus_topic','academic.syllabus_assignment','academic.lesson_plan','academic.lesson_plan_topic','academic.lesson_delivery','academic.lesson_review']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
-- Lifecycle, published-content immutability, temporal eligibility and authorization
-- require additional hardening before production use.
