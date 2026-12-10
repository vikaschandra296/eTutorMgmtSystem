CREATE SCHEMA hostel;
CREATE TABLE hostel.residence (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,code text NOT NULL,name text NOT NULL CHECK(length(trim(name))>0),
 status text NOT NULL CHECK(status IN ('ACTIVE','INACTIVE')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,branch_id,code),
 FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id)
);
CREATE TABLE hostel.room (
 tenant_id uuid NOT NULL,id uuid NOT NULL,residence_id uuid NOT NULL,code text NOT NULL,
 status text NOT NULL CHECK(status IN ('ACTIVE','MAINTENANCE','INACTIVE')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,residence_id,code),UNIQUE(tenant_id,id,residence_id),
 FOREIGN KEY(tenant_id,residence_id) REFERENCES hostel.residence(tenant_id,id)
);
CREATE TABLE hostel.bed (
 tenant_id uuid NOT NULL,id uuid NOT NULL,room_id uuid NOT NULL,residence_id uuid NOT NULL,code text NOT NULL,
 status text NOT NULL CHECK(status IN ('ACTIVE','MAINTENANCE','INACTIVE')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,room_id,code),UNIQUE(tenant_id,id,residence_id),
 FOREIGN KEY(tenant_id,room_id,residence_id) REFERENCES hostel.room(tenant_id,id,residence_id)
);
CREATE TABLE hostel.allocation (
 tenant_id uuid NOT NULL,id uuid NOT NULL,residence_id uuid NOT NULL,bed_id uuid NOT NULL,enrollment_id uuid NOT NULL,
 starts_on date NOT NULL,ends_on date,status text NOT NULL CHECK(status IN ('RESERVED','ACTIVE','CLOSED','CANCELLED')),
 CHECK(ends_on IS NULL OR ends_on>starts_on),CHECK(status<>'CLOSED' OR ends_on IS NOT NULL),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,id,residence_id),
 FOREIGN KEY(tenant_id,bed_id,residence_id) REFERENCES hostel.bed(tenant_id,id,residence_id),
 FOREIGN KEY(tenant_id,enrollment_id) REFERENCES student.enrollment(tenant_id,id),
 EXCLUDE USING gist(tenant_id WITH =,bed_id WITH =,daterange(starts_on,ends_on,'[)') WITH &&) WHERE(status<>'CANCELLED'),
 EXCLUDE USING gist(tenant_id WITH =,enrollment_id WITH =,daterange(starts_on,ends_on,'[)') WITH &&) WHERE(status<>'CANCELLED')
);
CREATE TABLE hostel.attendance (
 tenant_id uuid NOT NULL,allocation_id uuid NOT NULL,attendance_on date NOT NULL,
 status text NOT NULL CHECK(status IN ('PRESENT','ABSENT','ON_LEAVE')),recorded_by uuid NOT NULL,
 PRIMARY KEY(tenant_id,allocation_id,attendance_on),
 FOREIGN KEY(tenant_id,allocation_id) REFERENCES hostel.allocation(tenant_id,id),
 FOREIGN KEY(tenant_id,recorded_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE hostel.leave_request (
 tenant_id uuid NOT NULL,id uuid NOT NULL,allocation_id uuid NOT NULL,starts_at timestamptz NOT NULL,ends_at timestamptz NOT NULL,
 reason text NOT NULL CHECK(length(trim(reason))>0),status text NOT NULL CHECK(status IN ('REQUESTED','APPROVED','REJECTED','CANCELLED')),
 approved_by uuid,CHECK(ends_at>starts_at),CHECK(status<>'APPROVED' OR approved_by IS NOT NULL),
 PRIMARY KEY(tenant_id,id),FOREIGN KEY(tenant_id,allocation_id) REFERENCES hostel.allocation(tenant_id,id),
 FOREIGN KEY(tenant_id,approved_by) REFERENCES iam.membership(tenant_id,id),
 EXCLUDE USING gist(tenant_id WITH =,allocation_id WITH =,tstzrange(starts_at,ends_at,'[)') WITH &&) WHERE(status='APPROVED')
);
CREATE TABLE hostel.inventory_item (
 tenant_id uuid NOT NULL,id uuid NOT NULL,room_id uuid NOT NULL,code text NOT NULL,name text NOT NULL,
 quantity integer NOT NULL CHECK(quantity>=0),PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,room_id,code),
 FOREIGN KEY(tenant_id,room_id) REFERENCES hostel.room(tenant_id,id)
);
CREATE TABLE hostel.expense (
 tenant_id uuid NOT NULL,id uuid NOT NULL,residence_id uuid NOT NULL,incurred_on date NOT NULL,
 description text NOT NULL CHECK(length(trim(description))>0),amount numeric(19,4) NOT NULL CHECK(amount>0),
 currency char(3) NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),PRIMARY KEY(tenant_id,id),
 FOREIGN KEY(tenant_id,residence_id) REFERENCES hostel.residence(tenant_id,id)
);
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['hostel.residence','hostel.room','hostel.bed','hostel.allocation','hostel.attendance','hostel.leave_request','hostel.inventory_item','hostel.expense']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
