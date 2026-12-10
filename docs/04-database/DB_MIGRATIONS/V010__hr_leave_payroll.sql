CREATE TABLE hr.leave_type (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),id uuid NOT NULL,code text NOT NULL,name text NOT NULL,
 paid boolean NOT NULL,PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,code)
);
CREATE TABLE hr.leave_request (
 tenant_id uuid NOT NULL,id uuid NOT NULL,employee_id uuid NOT NULL,type_id uuid NOT NULL,
 starts_on date NOT NULL,ends_on date NOT NULL,units numeric(8,2) NOT NULL CHECK(units>0),
 status text NOT NULL CHECK(status IN ('DRAFT','SUBMITTED','APPROVED','REJECTED','CANCELLED')),
 approved_by uuid,version bigint NOT NULL DEFAULT 0,
 CHECK(ends_on>=starts_on),CHECK(status<>'APPROVED' OR approved_by IS NOT NULL),
 PRIMARY KEY(tenant_id,id),
 FOREIGN KEY(tenant_id,employee_id) REFERENCES hr.employee(tenant_id,id),
 FOREIGN KEY(tenant_id,type_id) REFERENCES hr.leave_type(tenant_id,id),
 FOREIGN KEY(tenant_id,approved_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE hr.pay_component (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),id uuid NOT NULL,code text NOT NULL,
 name text NOT NULL,kind text NOT NULL CHECK(kind IN ('EARNING','DEDUCTION','EMPLOYER_CONTRIBUTION')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,code)
);
CREATE TABLE hr.salary_revision (
 tenant_id uuid NOT NULL,id uuid NOT NULL,employee_id uuid NOT NULL,
 starts_on date NOT NULL,ends_on date,currency char(3) NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 CHECK(ends_on IS NULL OR ends_on>starts_on),PRIMARY KEY(tenant_id,id),
 FOREIGN KEY(tenant_id,employee_id) REFERENCES hr.employee(tenant_id,id),
 EXCLUDE USING gist(tenant_id WITH =,employee_id WITH =,daterange(starts_on,ends_on,'[)') WITH &&)
);
CREATE TABLE hr.salary_component (
 tenant_id uuid NOT NULL,revision_id uuid NOT NULL,component_id uuid NOT NULL,
 amount numeric(19,4) NOT NULL CHECK(amount>=0),PRIMARY KEY(tenant_id,revision_id,component_id),
 FOREIGN KEY(tenant_id,revision_id) REFERENCES hr.salary_revision(tenant_id,id),
 FOREIGN KEY(tenant_id,component_id) REFERENCES hr.pay_component(tenant_id,id)
);
CREATE TABLE hr.pay_period (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),id uuid NOT NULL,
 starts_on date NOT NULL,ends_on date NOT NULL,CHECK(ends_on>starts_on),
 PRIMARY KEY(tenant_id,id),
 EXCLUDE USING gist(tenant_id WITH =,daterange(starts_on,ends_on,'[)') WITH &&)
);
CREATE TABLE hr.payroll_run (
 tenant_id uuid NOT NULL,id uuid NOT NULL,period_id uuid NOT NULL,revision integer NOT NULL CHECK(revision>0),
 status text NOT NULL CHECK(status IN ('DRAFT','CALCULATED','APPROVED','POSTED','VOID')),
 prepared_by uuid NOT NULL,approved_by uuid,
 CHECK(approved_by IS NULL OR approved_by<>prepared_by),
 CHECK(status NOT IN ('APPROVED','POSTED') OR approved_by IS NOT NULL),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,period_id,revision),
 FOREIGN KEY(tenant_id,period_id) REFERENCES hr.pay_period(tenant_id,id),
 FOREIGN KEY(tenant_id,prepared_by) REFERENCES iam.membership(tenant_id,id),
 FOREIGN KEY(tenant_id,approved_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE UNIQUE INDEX payroll_posted_period ON hr.payroll_run(tenant_id,period_id) WHERE status='POSTED';
CREATE TABLE hr.payslip (
 tenant_id uuid NOT NULL,id uuid NOT NULL,run_id uuid NOT NULL,employee_id uuid NOT NULL,
 currency char(3) NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 gross numeric(19,4) NOT NULL CHECK(gross>=0),deductions numeric(19,4) NOT NULL CHECK(deductions>=0),
 net numeric(19,4) GENERATED ALWAYS AS (gross-deductions) STORED,
 calculation_snapshot jsonb NOT NULL,
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,run_id,employee_id),
 FOREIGN KEY(tenant_id,run_id) REFERENCES hr.payroll_run(tenant_id,id),
 FOREIGN KEY(tenant_id,employee_id) REFERENCES hr.employee(tenant_id,id)
);
DO $$ DECLARE t regclass; BEGIN FOREACH t IN ARRAY ARRAY['hr.leave_type','hr.leave_request','hr.pay_component','hr.salary_revision','hr.salary_component','hr.pay_period','hr.payroll_run','hr.payslip']::regclass[] LOOP
EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
END LOOP; END $$;