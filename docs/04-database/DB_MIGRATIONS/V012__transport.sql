CREATE SCHEMA transport;
CREATE TABLE transport.vehicle (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,
 registration_no text NOT NULL CHECK(length(trim(registration_no))>0),
 capacity integer NOT NULL CHECK(capacity>0),
 status text NOT NULL CHECK(status IN ('ACTIVE','MAINTENANCE','RETIRED')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,registration_no),UNIQUE(tenant_id,id,branch_id),
 FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id)
);
CREATE TABLE transport.driver (
 tenant_id uuid NOT NULL,id uuid NOT NULL,employee_id uuid NOT NULL,
 licence_no text NOT NULL CHECK(length(trim(licence_no))>0),licence_expires_on date NOT NULL,
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,employee_id),UNIQUE(tenant_id,licence_no),
 FOREIGN KEY(tenant_id,employee_id) REFERENCES hr.employee(tenant_id,id)
);
CREATE TABLE transport.route (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,code text NOT NULL,
 name text NOT NULL CHECK(length(trim(name))>0),direction text NOT NULL CHECK(direction IN ('PICKUP','DROPOFF')),
 active boolean NOT NULL DEFAULT true,
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,branch_id,code),UNIQUE(tenant_id,id,branch_id),UNIQUE(tenant_id,id,direction),
 FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id)
);
CREATE TABLE transport.stop (
 tenant_id uuid NOT NULL,id uuid NOT NULL,route_id uuid NOT NULL,
 name text NOT NULL CHECK(length(trim(name))>0),sequence_no integer NOT NULL CHECK(sequence_no>0),
 planned_time time,
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,route_id,sequence_no),UNIQUE(tenant_id,id,route_id),
 FOREIGN KEY(tenant_id,route_id) REFERENCES transport.route(tenant_id,id)
);
CREATE TABLE transport.assignment (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,route_id uuid NOT NULL,
 vehicle_id uuid NOT NULL,driver_id uuid NOT NULL,attendant_id uuid,
 starts_at timestamptz NOT NULL,ends_at timestamptz NOT NULL,
 CHECK(ends_at>starts_at),PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,id,route_id),
 FOREIGN KEY(tenant_id,route_id,branch_id) REFERENCES transport.route(tenant_id,id,branch_id),
 FOREIGN KEY(tenant_id,vehicle_id,branch_id) REFERENCES transport.vehicle(tenant_id,id,branch_id),
 FOREIGN KEY(tenant_id,driver_id) REFERENCES transport.driver(tenant_id,id),
 FOREIGN KEY(tenant_id,attendant_id) REFERENCES hr.employee(tenant_id,id),
 EXCLUDE USING gist(tenant_id WITH =,vehicle_id WITH =,tstzrange(starts_at,ends_at,'[)') WITH &&),
 EXCLUDE USING gist(tenant_id WITH =,driver_id WITH =,tstzrange(starts_at,ends_at,'[)') WITH &&)
);
CREATE TABLE transport.allocation (
 tenant_id uuid NOT NULL,id uuid NOT NULL,enrollment_id uuid NOT NULL,route_id uuid NOT NULL,stop_id uuid NOT NULL,
 direction text NOT NULL,starts_on date NOT NULL,ends_on date,
 CHECK(ends_on IS NULL OR ends_on>starts_on),PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,id,route_id),
 FOREIGN KEY(tenant_id,enrollment_id) REFERENCES student.enrollment(tenant_id,id),
 FOREIGN KEY(tenant_id,route_id,direction) REFERENCES transport.route(tenant_id,id,direction),
 FOREIGN KEY(tenant_id,stop_id,route_id) REFERENCES transport.stop(tenant_id,id,route_id),
 EXCLUDE USING gist(tenant_id WITH =,enrollment_id WITH =,direction WITH =,daterange(starts_on,ends_on,'[)') WITH &&)
);
CREATE TABLE transport.trip (
 tenant_id uuid NOT NULL,id uuid NOT NULL,assignment_id uuid NOT NULL,route_id uuid NOT NULL,
 status text NOT NULL CHECK(status IN ('PLANNED','STARTED','COMPLETED','CANCELLED')),
 started_at timestamptz,ended_at timestamptz,start_km numeric(12,2),end_km numeric(12,2),
 CHECK(start_km>=0),CHECK(end_km>=start_km),CHECK(ended_at IS NULL OR ended_at>=started_at),
 CHECK(status NOT IN ('STARTED','COMPLETED') OR (started_at IS NOT NULL AND start_km IS NOT NULL)),
 CHECK(status<>'COMPLETED' OR (ended_at IS NOT NULL AND end_km IS NOT NULL)),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,id,route_id),UNIQUE(tenant_id,assignment_id),
 FOREIGN KEY(tenant_id,assignment_id,route_id) REFERENCES transport.assignment(tenant_id,id,route_id)
);
CREATE TABLE transport.boarding (
 tenant_id uuid NOT NULL,trip_id uuid NOT NULL,allocation_id uuid NOT NULL,route_id uuid NOT NULL,
 status text NOT NULL CHECK(status IN ('BOARDED','ABSENT','ALIGHTED')),recorded_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(tenant_id,trip_id,allocation_id),
 FOREIGN KEY(tenant_id,trip_id,route_id) REFERENCES transport.trip(tenant_id,id,route_id),
 FOREIGN KEY(tenant_id,allocation_id,route_id) REFERENCES transport.allocation(tenant_id,id,route_id)
);
CREATE TABLE transport.expense (
 tenant_id uuid NOT NULL,id uuid NOT NULL,trip_id uuid NOT NULL,
 kind text NOT NULL CHECK(kind IN ('FUEL','TOLL','PARKING','OTHER')),
 amount numeric(19,4) NOT NULL CHECK(amount>0),currency char(3) NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 reference text,PRIMARY KEY(tenant_id,id),
 FOREIGN KEY(tenant_id,trip_id) REFERENCES transport.trip(tenant_id,id)
);
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['transport.vehicle','transport.driver','transport.route','transport.stop','transport.assignment','transport.allocation','transport.trip','transport.boarding','transport.expense']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
