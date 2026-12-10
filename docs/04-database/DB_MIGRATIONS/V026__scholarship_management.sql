-- V026: scholarship funding, awards and disbursement records.
ALTER TABLE finance.fee_account ADD UNIQUE(tenant_id,id,enrollment_id,currency);
CREATE TABLE finance.scholarship_provider (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),id uuid NOT NULL,code text NOT NULL CHECK(trim(code)<>''),name text NOT NULL CHECK(trim(name)<>''),kind text NOT NULL CHECK(kind IN ('INSTITUTION','GOVERNMENT','PRIVATE','OTHER')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,code)
);
CREATE TABLE finance.scholarship_scheme (
 tenant_id uuid NOT NULL,id uuid NOT NULL,provider_id uuid NOT NULL,code text NOT NULL CHECK(trim(code)<>''),revision integer NOT NULL CHECK(revision>0),name text NOT NULL CHECK(trim(name)<>''),eligibility jsonb NOT NULL CHECK(jsonb_typeof(eligibility)='object'),status text NOT NULL DEFAULT 'DRAFT' CHECK(status IN ('DRAFT','ACTIVE','RETIRED')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,provider_id,code,revision),FOREIGN KEY(tenant_id,provider_id) REFERENCES finance.scholarship_provider(tenant_id,id)
);
CREATE TABLE finance.scholarship_budget (
 tenant_id uuid NOT NULL,id uuid NOT NULL,scheme_id uuid NOT NULL,year_id uuid NOT NULL,currency char(3) NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),allocated_amount numeric(19,4) NOT NULL CHECK(allocated_amount>0),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,scheme_id,year_id,currency),UNIQUE(tenant_id,id,scheme_id,currency),
 FOREIGN KEY(tenant_id,scheme_id) REFERENCES finance.scholarship_scheme(tenant_id,id),FOREIGN KEY(tenant_id,year_id) REFERENCES academic.academic_year(tenant_id,id)
);
CREATE TABLE finance.scholarship_application (
 tenant_id uuid NOT NULL,id uuid NOT NULL,scheme_id uuid NOT NULL,enrollment_id uuid NOT NULL,requested_by uuid NOT NULL,reviewed_by uuid,status text NOT NULL DEFAULT 'SUBMITTED' CHECK(status IN ('SUBMITTED','APPROVED','REJECTED','WITHDRAWN')),reason text,submitted_at timestamptz NOT NULL DEFAULT now(),
 CHECK(reviewed_by IS NULL OR reviewed_by<>requested_by),CHECK(status NOT IN ('APPROVED','REJECTED') OR reviewed_by IS NOT NULL),CHECK(status<>'REJECTED' OR (reason IS NOT NULL AND trim(reason)<>'')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,scheme_id,enrollment_id),UNIQUE(tenant_id,id,scheme_id,enrollment_id),
 FOREIGN KEY(tenant_id,scheme_id) REFERENCES finance.scholarship_scheme(tenant_id,id),FOREIGN KEY(tenant_id,enrollment_id) REFERENCES student.enrollment(tenant_id,id),FOREIGN KEY(tenant_id,requested_by) REFERENCES iam.membership(tenant_id,id),FOREIGN KEY(tenant_id,reviewed_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE finance.scholarship_award (
 tenant_id uuid NOT NULL,id uuid NOT NULL,application_id uuid NOT NULL,scheme_id uuid NOT NULL,enrollment_id uuid NOT NULL,budget_id uuid NOT NULL,currency char(3) NOT NULL,amount numeric(19,4) NOT NULL CHECK(amount>0),status text NOT NULL DEFAULT 'ACTIVE' CHECK(status IN ('ACTIVE','CANCELLED','COMPLETED')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,application_id),UNIQUE(tenant_id,id,enrollment_id,currency),UNIQUE(tenant_id,id,budget_id,currency),
 FOREIGN KEY(tenant_id,application_id,scheme_id,enrollment_id) REFERENCES finance.scholarship_application(tenant_id,id,scheme_id,enrollment_id),
 FOREIGN KEY(tenant_id,budget_id,scheme_id,currency) REFERENCES finance.scholarship_budget(tenant_id,id,scheme_id,currency)
);
CREATE TABLE finance.scholarship_funding_receipt (
 tenant_id uuid NOT NULL,id uuid NOT NULL,budget_id uuid NOT NULL,reference text NOT NULL CHECK(trim(reference)<>''),amount numeric(19,4) NOT NULL CHECK(amount>0),received_at timestamptz NOT NULL,recorded_by uuid NOT NULL,
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,budget_id,reference),FOREIGN KEY(tenant_id,budget_id) REFERENCES finance.scholarship_budget(tenant_id,id),FOREIGN KEY(tenant_id,recorded_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE finance.scholarship_disbursement (
 tenant_id uuid NOT NULL,id uuid NOT NULL,award_id uuid NOT NULL,enrollment_id uuid NOT NULL,currency char(3) NOT NULL,amount numeric(19,4) NOT NULL CHECK(amount>0),idempotency_key text NOT NULL CHECK(trim(idempotency_key)<>''),method text NOT NULL CHECK(method IN ('FEE_CREDIT','DIRECT')),status text NOT NULL DEFAULT 'PENDING' CHECK(status IN ('PENDING','SETTLED','FAILED')),settled_at timestamptz,
 CHECK(status<>'SETTLED' OR settled_at IS NOT NULL),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,idempotency_key),UNIQUE(tenant_id,id,enrollment_id,currency,method),
 FOREIGN KEY(tenant_id,award_id,enrollment_id,currency) REFERENCES finance.scholarship_award(tenant_id,id,enrollment_id,currency)
);
CREATE TABLE finance.scholarship_fee_credit (
 tenant_id uuid NOT NULL,disbursement_id uuid NOT NULL,enrollment_id uuid NOT NULL,currency char(3) NOT NULL,method text NOT NULL DEFAULT 'FEE_CREDIT' CHECK(method='FEE_CREDIT'),account_id uuid NOT NULL,demand_id uuid NOT NULL,amount numeric(19,4) NOT NULL CHECK(amount>0),
 PRIMARY KEY(tenant_id,disbursement_id,demand_id),
 FOREIGN KEY(tenant_id,disbursement_id,enrollment_id,currency,method) REFERENCES finance.scholarship_disbursement(tenant_id,id,enrollment_id,currency,method),
 FOREIGN KEY(tenant_id,account_id,enrollment_id,currency) REFERENCES finance.fee_account(tenant_id,id,enrollment_id,currency),
 FOREIGN KEY(tenant_id,demand_id,account_id) REFERENCES finance.demand(tenant_id,id,account_id)
);
CREATE INDEX scholarship_application_status ON finance.scholarship_application(tenant_id,scheme_id,status);
CREATE INDEX scholarship_award_budget ON finance.scholarship_award(tenant_id,budget_id,status);
CREATE INDEX scholarship_disbursement_status ON finance.scholarship_disbursement(tenant_id,award_id,status);
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['finance.scholarship_provider','finance.scholarship_scheme','finance.scholarship_budget','finance.scholarship_application','finance.scholarship_award','finance.scholarship_funding_receipt','finance.scholarship_disbursement','finance.scholarship_fee_credit']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
