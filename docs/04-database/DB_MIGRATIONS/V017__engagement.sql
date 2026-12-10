CREATE SCHEMA engagement;
CREATE TABLE engagement.event (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,code text NOT NULL,title text NOT NULL CHECK(length(trim(title))>0),starts_at timestamptz NOT NULL,ends_at timestamptz NOT NULL,capacity integer CHECK(capacity>0),status text NOT NULL CHECK(status IN ('DRAFT','PUBLISHED','CANCELLED','COMPLETED')),CHECK(ends_at>starts_at),PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,branch_id,code),FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id)
);
CREATE TABLE engagement.event_registration (
 tenant_id uuid NOT NULL,event_id uuid NOT NULL,student_id uuid NOT NULL,status text NOT NULL CHECK(status IN ('REGISTERED','CANCELLED','ATTENDED','ABSENT')),registered_at timestamptz NOT NULL DEFAULT now(),PRIMARY KEY(tenant_id,event_id,student_id),FOREIGN KEY(tenant_id,event_id) REFERENCES engagement.event(tenant_id,id),FOREIGN KEY(tenant_id,student_id) REFERENCES student.person(tenant_id,id)
);
CREATE TABLE engagement.pta (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,year_id uuid NOT NULL,name text NOT NULL CHECK(length(trim(name))>0),PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,branch_id,year_id),FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id),FOREIGN KEY(tenant_id,year_id) REFERENCES academic.academic_year(tenant_id,id)
);
CREATE TABLE engagement.pta_member (
 tenant_id uuid NOT NULL,pta_id uuid NOT NULL,id uuid NOT NULL,guardian_id uuid,employee_id uuid,role_code text NOT NULL CHECK(role_code IN ('MEMBER','CHAIR','SECRETARY','TREASURER')),status text NOT NULL CHECK(status IN ('ACTIVE','INACTIVE')),CHECK(num_nonnulls(guardian_id,employee_id)=1),PRIMARY KEY(tenant_id,pta_id,id),UNIQUE(tenant_id,pta_id,guardian_id),UNIQUE(tenant_id,pta_id,employee_id),FOREIGN KEY(tenant_id,pta_id) REFERENCES engagement.pta(tenant_id,id),FOREIGN KEY(tenant_id,guardian_id) REFERENCES student.guardian(tenant_id,id),FOREIGN KEY(tenant_id,employee_id) REFERENCES hr.employee(tenant_id,id)
);
CREATE TABLE engagement.volunteer_assignment (
 tenant_id uuid NOT NULL,id uuid NOT NULL,event_id uuid NOT NULL,pta_id uuid NOT NULL,member_id uuid NOT NULL,duty text NOT NULL CHECK(length(trim(duty))>0),status text NOT NULL CHECK(status IN ('ASSIGNED','COMPLETED','CANCELLED')),PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,event_id,pta_id,member_id,duty),FOREIGN KEY(tenant_id,event_id) REFERENCES engagement.event(tenant_id,id),FOREIGN KEY(tenant_id,pta_id,member_id) REFERENCES engagement.pta_member(tenant_id,pta_id,id)
);
CREATE TABLE engagement.club (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,year_id uuid NOT NULL,code text NOT NULL,name text NOT NULL CHECK(length(trim(name))>0),kind text NOT NULL CHECK(kind IN ('SPORT','ART','ACADEMIC','SERVICE','OTHER')),capacity integer CHECK(capacity>0),PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,branch_id,year_id,code),FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id),FOREIGN KEY(tenant_id,year_id) REFERENCES academic.academic_year(tenant_id,id)
);
CREATE TABLE engagement.club_member (
 tenant_id uuid NOT NULL,club_id uuid NOT NULL,student_id uuid NOT NULL,joined_on date NOT NULL,left_on date,CHECK(left_on IS NULL OR left_on>=joined_on),PRIMARY KEY(tenant_id,club_id,student_id),FOREIGN KEY(tenant_id,club_id) REFERENCES engagement.club(tenant_id,id),FOREIGN KEY(tenant_id,student_id) REFERENCES student.person(tenant_id,id)
);
CREATE TABLE engagement.competition (
 tenant_id uuid NOT NULL,id uuid NOT NULL,event_id uuid NOT NULL,code text NOT NULL,title text NOT NULL CHECK(length(trim(title))>0),status text NOT NULL CHECK(status IN ('PLANNED','COMPLETED','CANCELLED')),PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,event_id,code),FOREIGN KEY(tenant_id,event_id) REFERENCES engagement.event(tenant_id,id)
);
CREATE TABLE engagement.achievement (
 tenant_id uuid NOT NULL,id uuid NOT NULL,competition_id uuid NOT NULL,student_id uuid NOT NULL,award text NOT NULL CHECK(length(trim(award))>0),rank integer CHECK(rank>0),recorded_by uuid NOT NULL,PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,competition_id,student_id,award),FOREIGN KEY(tenant_id,competition_id) REFERENCES engagement.competition(tenant_id,id),FOREIGN KEY(tenant_id,student_id) REFERENCES student.person(tenant_id,id),FOREIGN KEY(tenant_id,recorded_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE INDEX engagement_event_calendar ON engagement.event(tenant_id,branch_id,starts_at);
CREATE INDEX engagement_student_events ON engagement.event_registration(tenant_id,student_id);
CREATE INDEX engagement_student_clubs ON engagement.club_member(tenant_id,student_id);
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['engagement.event','engagement.event_registration','engagement.pta','engagement.pta_member','engagement.volunteer_assignment','engagement.club','engagement.club_member','engagement.competition','engagement.achievement']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
