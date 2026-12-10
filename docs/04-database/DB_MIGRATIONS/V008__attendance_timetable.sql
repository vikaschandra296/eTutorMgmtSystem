CREATE SCHEMA attendance;
CREATE TABLE academic.timetable_slot (
 tenant_id uuid NOT NULL,id uuid NOT NULL,group_id uuid NOT NULL,subject_id uuid NOT NULL,
 teacher_id uuid NOT NULL,facility_id uuid,starts_at timestamptz NOT NULL,ends_at timestamptz NOT NULL,
 status text NOT NULL CHECK(status IN ('SCHEDULED','CANCELLED')),
 CHECK(ends_at>starts_at),PRIMARY KEY(tenant_id,id),
 UNIQUE(tenant_id,id,group_id),
 FOREIGN KEY(tenant_id,group_id,subject_id) REFERENCES academic.group_subject(tenant_id,group_id,subject_id),
 FOREIGN KEY(tenant_id,teacher_id) REFERENCES hr.employee(tenant_id,id),
 FOREIGN KEY(tenant_id,facility_id) REFERENCES institution.facility(tenant_id,id),
 EXCLUDE USING gist(tenant_id WITH =,group_id WITH =,tstzrange(starts_at,ends_at,'[)') WITH &&) WHERE(status='SCHEDULED'),
 EXCLUDE USING gist(tenant_id WITH =,teacher_id WITH =,tstzrange(starts_at,ends_at,'[)') WITH &&) WHERE(status='SCHEDULED'),
 EXCLUDE USING gist(tenant_id WITH =,facility_id WITH =,tstzrange(starts_at,ends_at,'[)') WITH &&) WHERE(status='SCHEDULED')
);
ALTER TABLE student.enrollment ADD UNIQUE(tenant_id,id,group_id);
CREATE TABLE attendance.session (
 tenant_id uuid NOT NULL,id uuid NOT NULL,group_id uuid NOT NULL,slot_id uuid,
 attendance_date date NOT NULL,kind text NOT NULL CHECK(kind IN ('DAILY','PERIOD')),
 status text NOT NULL CHECK(status IN ('OPEN','FINALIZED')),
 CHECK((kind='DAILY' AND slot_id IS NULL) OR (kind='PERIOD' AND slot_id IS NOT NULL)),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,id,group_id),
 FOREIGN KEY(tenant_id,group_id) REFERENCES academic.learning_group(tenant_id,id),
 FOREIGN KEY(tenant_id,slot_id,group_id) REFERENCES academic.timetable_slot(tenant_id,id,group_id)
);
CREATE UNIQUE INDEX daily_session ON attendance.session(tenant_id,group_id,attendance_date) WHERE kind='DAILY';
CREATE UNIQUE INDEX period_session ON attendance.session(tenant_id,slot_id) WHERE kind='PERIOD';
CREATE TABLE attendance.record (
 tenant_id uuid NOT NULL,session_id uuid NOT NULL,enrollment_id uuid NOT NULL,group_id uuid NOT NULL,
 status text NOT NULL CHECK(status IN ('PRESENT','ABSENT','LATE','EXCUSED')),
 version bigint NOT NULL DEFAULT 0,PRIMARY KEY(tenant_id,session_id,enrollment_id),
 FOREIGN KEY(tenant_id,session_id,group_id) REFERENCES attendance.session(tenant_id,id,group_id),
 FOREIGN KEY(tenant_id,enrollment_id,group_id) REFERENCES student.enrollment(tenant_id,id,group_id)
);
CREATE TABLE attendance.correction (
 tenant_id uuid NOT NULL,id uuid NOT NULL,session_id uuid NOT NULL,enrollment_id uuid NOT NULL,
 previous_status text NOT NULL CHECK(previous_status IN ('PRESENT','ABSENT','LATE','EXCUSED')),
 new_status text NOT NULL CHECK(new_status IN ('PRESENT','ABSENT','LATE','EXCUSED')),
 reason text NOT NULL CHECK(length(trim(reason))>0),actor_id uuid NOT NULL,changed_at timestamptz NOT NULL DEFAULT now(),
 CHECK(previous_status<>new_status),PRIMARY KEY(tenant_id,id),
 FOREIGN KEY(tenant_id,session_id,enrollment_id) REFERENCES attendance.record(tenant_id,session_id,enrollment_id),
 FOREIGN KEY(tenant_id,actor_id) REFERENCES iam.membership(tenant_id,id)
);
DO $$ DECLARE t regclass; BEGIN FOREACH t IN ARRAY ARRAY['academic.timetable_slot','attendance.session','attendance.record','attendance.correction']::regclass[] LOOP
EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
END LOOP; END $$;
