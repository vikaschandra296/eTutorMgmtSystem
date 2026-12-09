-- V023: question bank and paper generation foundation
CREATE TABLE examination.question_bank (
 tenant_id uuid NOT NULL,id uuid NOT NULL,subject_id uuid NOT NULL,syllabus_id uuid NOT NULL,code text NOT NULL CHECK(trim(code)<>''),name text NOT NULL CHECK(trim(name)<>''),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,subject_id,code),UNIQUE(tenant_id,id,syllabus_id),
 FOREIGN KEY(tenant_id,syllabus_id,subject_id) REFERENCES academic.syllabus(tenant_id,id,subject_id)
);
CREATE TABLE examination.question (
 tenant_id uuid NOT NULL,id uuid NOT NULL,bank_id uuid NOT NULL,syllabus_id uuid NOT NULL,topic_id uuid NOT NULL,code text NOT NULL CHECK(trim(code)<>''),revision integer NOT NULL CHECK(revision>0),body text NOT NULL CHECK(trim(body)<>''),kind text NOT NULL CHECK(kind IN ('SINGLE_CHOICE','MULTIPLE_CHOICE','TRUE_FALSE','FILL_BLANK','SHORT_ANSWER','LONG_ANSWER','NUMERICAL','DESCRIPTIVE')),difficulty text NOT NULL CHECK(difficulty IN ('EASY','MEDIUM','HARD')),marks numeric(9,2) NOT NULL CHECK(marks>0),created_by uuid NOT NULL,approved_by uuid,status text NOT NULL DEFAULT 'DRAFT' CHECK(status IN ('DRAFT','APPROVED','RETIRED')),
 CHECK(approved_by IS NULL OR approved_by<>created_by),CHECK(status='DRAFT' OR approved_by IS NOT NULL),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,bank_id,code,revision),UNIQUE(tenant_id,id,bank_id,code,marks,status),
 FOREIGN KEY(tenant_id,bank_id,syllabus_id) REFERENCES examination.question_bank(tenant_id,id,syllabus_id),
 FOREIGN KEY(tenant_id,topic_id,syllabus_id) REFERENCES academic.syllabus_topic(tenant_id,id,syllabus_id),
 FOREIGN KEY(tenant_id,created_by) REFERENCES iam.membership(tenant_id,id),FOREIGN KEY(tenant_id,approved_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE examination.question_option (
 tenant_id uuid NOT NULL,question_id uuid NOT NULL,id uuid NOT NULL,sequence_no integer NOT NULL CHECK(sequence_no>0),body text NOT NULL CHECK(trim(body)<>''),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,question_id,sequence_no),UNIQUE(tenant_id,question_id,id),
 FOREIGN KEY(tenant_id,question_id) REFERENCES examination.question(tenant_id,id)
);
CREATE TABLE examination.question_answer (
 tenant_id uuid NOT NULL,id uuid NOT NULL,question_id uuid NOT NULL,option_id uuid,answer_text text,
 CHECK((option_id IS NOT NULL AND answer_text IS NULL) OR (option_id IS NULL AND nullif(trim(answer_text),'') IS NOT NULL)),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,question_id,option_id),
 FOREIGN KEY(tenant_id,question_id) REFERENCES examination.question(tenant_id,id),
 FOREIGN KEY(tenant_id,question_id,option_id) REFERENCES examination.question_option(tenant_id,question_id,id)
);
CREATE TABLE examination.paper_template (
 tenant_id uuid NOT NULL,id uuid NOT NULL,bank_id uuid NOT NULL,code text NOT NULL CHECK(trim(code)<>''),revision integer NOT NULL CHECK(revision>0),title text NOT NULL CHECK(trim(title)<>''),total_marks numeric(9,2) NOT NULL CHECK(total_marks>0),duration_minutes integer NOT NULL CHECK(duration_minutes>0),status text NOT NULL DEFAULT 'DRAFT' CHECK(status IN ('DRAFT','APPROVED','RETIRED')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,bank_id,code,revision),UNIQUE(tenant_id,id,bank_id,total_marks),
 FOREIGN KEY(tenant_id,bank_id) REFERENCES examination.question_bank(tenant_id,id)
);
CREATE TABLE examination.paper_template_section (
 tenant_id uuid NOT NULL,id uuid NOT NULL,template_id uuid NOT NULL,sequence_no integer NOT NULL CHECK(sequence_no>0),title text NOT NULL CHECK(trim(title)<>''),question_count integer NOT NULL CHECK(question_count>0),section_marks numeric(9,2) NOT NULL CHECK(section_marks>0),selection_rules jsonb NOT NULL DEFAULT '{}' CHECK(jsonb_typeof(selection_rules)='object'),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,template_id,sequence_no),UNIQUE(tenant_id,id,template_id,section_marks,question_count),
 FOREIGN KEY(tenant_id,template_id) REFERENCES examination.paper_template(tenant_id,id)
);
CREATE TABLE examination.question_paper (
 tenant_id uuid NOT NULL,id uuid NOT NULL,template_id uuid NOT NULL,bank_id uuid NOT NULL,code text NOT NULL CHECK(trim(code)<>''),revision integer NOT NULL CHECK(revision>0),total_marks numeric(9,2) NOT NULL,created_by uuid NOT NULL,approved_by uuid,published_at timestamptz,status text NOT NULL DEFAULT 'DRAFT' CHECK(status IN ('DRAFT','PUBLISHED')),
 CHECK(approved_by IS NULL OR approved_by<>created_by),CHECK(status<>'PUBLISHED' OR (approved_by IS NOT NULL AND published_at IS NOT NULL)),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,bank_id,code,revision),UNIQUE(tenant_id,id,template_id,bank_id),
 FOREIGN KEY(tenant_id,template_id,bank_id,total_marks) REFERENCES examination.paper_template(tenant_id,id,bank_id,total_marks),
 FOREIGN KEY(tenant_id,created_by) REFERENCES iam.membership(tenant_id,id),FOREIGN KEY(tenant_id,approved_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE examination.question_paper_section (
 tenant_id uuid NOT NULL,id uuid NOT NULL,paper_id uuid NOT NULL,template_id uuid NOT NULL,bank_id uuid NOT NULL,template_section_id uuid NOT NULL,section_marks numeric(9,2) NOT NULL,question_count integer NOT NULL,
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,paper_id,template_section_id),UNIQUE(tenant_id,id,paper_id,bank_id),
 FOREIGN KEY(tenant_id,paper_id,template_id,bank_id) REFERENCES examination.question_paper(tenant_id,id,template_id,bank_id),
 FOREIGN KEY(tenant_id,template_section_id,template_id,section_marks,question_count) REFERENCES examination.paper_template_section(tenant_id,id,template_id,section_marks,question_count)
);
CREATE TABLE examination.question_paper_item (
 tenant_id uuid NOT NULL,paper_id uuid NOT NULL,section_id uuid NOT NULL,bank_id uuid NOT NULL,question_id uuid NOT NULL,question_code text NOT NULL,marks numeric(9,2) NOT NULL,question_status text NOT NULL DEFAULT 'APPROVED' CHECK(question_status='APPROVED'),sequence_no integer NOT NULL CHECK(sequence_no>0),
 PRIMARY KEY(tenant_id,section_id,sequence_no),UNIQUE(tenant_id,paper_id,question_code),
 FOREIGN KEY(tenant_id,section_id,paper_id,bank_id) REFERENCES examination.question_paper_section(tenant_id,id,paper_id,bank_id),
 FOREIGN KEY(tenant_id,question_id,bank_id,question_code,marks,question_status) REFERENCES examination.question(tenant_id,id,bank_id,code,marks,status)
);
CREATE TABLE examination.paper_generation_run (
 tenant_id uuid NOT NULL,id uuid NOT NULL,paper_id uuid NOT NULL,idempotency_key text NOT NULL CHECK(trim(idempotency_key)<>''),method text NOT NULL CHECK(method IN ('MANUAL','AUTOMATIC')),seed bigint,algorithm_version text,parameters jsonb NOT NULL DEFAULT '{}' CHECK(jsonb_typeof(parameters)='object'),created_at timestamptz NOT NULL DEFAULT now(),
 CHECK(method<>'AUTOMATIC' OR (seed IS NOT NULL AND nullif(trim(algorithm_version),'') IS NOT NULL)),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,idempotency_key),
 FOREIGN KEY(tenant_id,paper_id) REFERENCES examination.question_paper(tenant_id,id)
);
CREATE INDEX question_selection ON examination.question(tenant_id,bank_id,topic_id,difficulty,kind) WHERE status='APPROVED';
CREATE INDEX question_paper_status ON examination.question_paper(tenant_id,bank_id,status);
CREATE INDEX paper_generation_history ON examination.paper_generation_run(tenant_id,paper_id,created_at);
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['examination.question_bank','examination.question','examination.question_option','examination.question_answer','examination.paper_template','examination.paper_template_section','examination.question_paper','examination.question_paper_section','examination.question_paper_item','examination.paper_generation_run']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
-- Pending: aggregate marks/count validation, lifecycle and immutable publication,
-- answer cardinality/type checks, answer-key grants, generation algorithm and concurrency.
-- Referenced approved question revisions cannot change status while used by a paper.
