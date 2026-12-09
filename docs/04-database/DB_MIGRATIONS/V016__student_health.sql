CREATE SCHEMA health;
CREATE TABLE health.profile (
 tenant_id uuid NOT NULL, student_id uuid NOT NULL, blood_group text CHECK(blood_group IN ('A+','A-','B+','B-','AB+','AB-','O+','O-','UNKNOWN')), updated_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(tenant_id,student_id), FOREIGN KEY(tenant_id,student_id) REFERENCES student.person(tenant_id,id)
);
CREATE TABLE health.allergy (
 tenant_id uuid NOT NULL,id uuid NOT NULL,student_id uuid NOT NULL,substance text NOT NULL CHECK(length(trim(substance))>0),severity text NOT NULL CHECK(severity IN ('UNKNOWN','MILD','MODERATE','SEVERE')),status text NOT NULL CHECK(status IN ('ACTIVE','RESOLVED','ENTERED_IN_ERROR')),PRIMARY KEY(tenant_id,id),FOREIGN KEY(tenant_id,student_id) REFERENCES health.profile(tenant_id,student_id)
);
CREATE TABLE health.immunization (
 tenant_id uuid NOT NULL,id uuid NOT NULL,student_id uuid NOT NULL,vaccine_code text NOT NULL CHECK(length(trim(vaccine_code))>0),dose_no integer NOT NULL CHECK(dose_no>0),administered_on date NOT NULL,recorded_by uuid NOT NULL,PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,student_id,vaccine_code,dose_no),FOREIGN KEY(tenant_id,student_id) REFERENCES health.profile(tenant_id,student_id),FOREIGN KEY(tenant_id,recorded_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE health.checkup_template (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),id uuid NOT NULL,code text NOT NULL,name text NOT NULL,revision integer NOT NULL CHECK(revision>0),status text NOT NULL CHECK(status IN ('DRAFT','PUBLISHED','RETIRED')),PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,code,revision)
);
CREATE TABLE health.template_item (
 tenant_id uuid NOT NULL,template_id uuid NOT NULL,id uuid NOT NULL,code text NOT NULL,label text NOT NULL,value_kind text NOT NULL CHECK(value_kind IN ('NUMBER','TEXT','BOOLEAN')),unit text,PRIMARY KEY(tenant_id,template_id,id),UNIQUE(tenant_id,template_id,code),UNIQUE(tenant_id,template_id,id,value_kind),FOREIGN KEY(tenant_id,template_id) REFERENCES health.checkup_template(tenant_id,id)
);
CREATE TABLE health.checkup (
 tenant_id uuid NOT NULL,id uuid NOT NULL,student_id uuid NOT NULL,template_id uuid NOT NULL,examined_at timestamptz NOT NULL,recorded_by uuid NOT NULL,status text NOT NULL CHECK(status IN ('DRAFT','COMPLETED','VOID')),PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,id,template_id),FOREIGN KEY(tenant_id,student_id) REFERENCES health.profile(tenant_id,student_id),FOREIGN KEY(tenant_id,template_id) REFERENCES health.checkup_template(tenant_id,id),FOREIGN KEY(tenant_id,recorded_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE health.observation (
 tenant_id uuid NOT NULL,checkup_id uuid NOT NULL,template_id uuid NOT NULL,item_id uuid NOT NULL,value_kind text NOT NULL,numeric_value numeric(18,6),text_value text,boolean_value boolean,
 CHECK((value_kind='NUMBER' AND numeric_value IS NOT NULL AND text_value IS NULL AND boolean_value IS NULL) OR (value_kind='TEXT' AND numeric_value IS NULL AND text_value IS NOT NULL AND boolean_value IS NULL) OR (value_kind='BOOLEAN' AND numeric_value IS NULL AND text_value IS NULL AND boolean_value IS NOT NULL)),
 PRIMARY KEY(tenant_id,checkup_id,item_id),FOREIGN KEY(tenant_id,checkup_id,template_id) REFERENCES health.checkup(tenant_id,id,template_id),FOREIGN KEY(tenant_id,template_id,item_id,value_kind) REFERENCES health.template_item(tenant_id,template_id,id,value_kind)
);
CREATE TABLE health.incident (
 tenant_id uuid NOT NULL,id uuid NOT NULL,student_id uuid NOT NULL,branch_id uuid NOT NULL,occurred_at timestamptz NOT NULL,recorded_by uuid NOT NULL,description text NOT NULL CHECK(length(trim(description))>0),status text NOT NULL CHECK(status IN ('OPEN','CLOSED','VOID')),closed_at timestamptz,
 CHECK(status<>'CLOSED' OR closed_at IS NOT NULL),CHECK(closed_at IS NULL OR closed_at>=occurred_at),PRIMARY KEY(tenant_id,id),FOREIGN KEY(tenant_id,student_id) REFERENCES health.profile(tenant_id,student_id),FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id),FOREIGN KEY(tenant_id,recorded_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE health.emergency_contact (
 tenant_id uuid NOT NULL,id uuid NOT NULL,student_id uuid NOT NULL,name text NOT NULL CHECK(length(trim(name))>0),phone text NOT NULL CHECK(length(trim(phone))>0),relationship text NOT NULL CHECK(length(trim(relationship))>0),priority integer NOT NULL CHECK(priority>0),PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,student_id,priority),FOREIGN KEY(tenant_id,student_id) REFERENCES health.profile(tenant_id,student_id)
);
CREATE INDEX health_checkup_history ON health.checkup(tenant_id,student_id,examined_at);
CREATE INDEX health_incident_history ON health.incident(tenant_id,student_id,occurred_at);
CREATE INDEX health_active_allergies ON health.allergy(tenant_id,student_id) WHERE status='ACTIVE';
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['health.profile','health.allergy','health.immunization','health.checkup_template','health.template_item','health.checkup','health.observation','health.incident','health.emergency_contact']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
REVOKE ALL ON SCHEMA health FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA health FROM PUBLIC;
