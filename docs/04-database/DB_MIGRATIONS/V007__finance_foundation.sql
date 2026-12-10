CREATE SCHEMA finance;
CREATE TABLE finance.fee_head (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),id uuid NOT NULL,code text NOT NULL,name text NOT NULL,
 kind text NOT NULL CHECK(kind IN ('REVENUE','DEPOSIT')),PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,code)
);
CREATE TABLE finance.fee_structure (
 tenant_id uuid NOT NULL,id uuid NOT NULL,group_id uuid NOT NULL,revision integer NOT NULL CHECK(revision>0),
 currency char(3) NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),status text NOT NULL CHECK(status IN ('DRAFT','PUBLISHED','RETIRED')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,group_id,revision),
 FOREIGN KEY(tenant_id,group_id) REFERENCES academic.learning_group(tenant_id,id)
);
CREATE TABLE finance.installment (
 tenant_id uuid NOT NULL,id uuid NOT NULL,structure_id uuid NOT NULL,head_id uuid NOT NULL,due_on date NOT NULL,
 amount numeric(19,4) NOT NULL CHECK(amount>0),PRIMARY KEY(tenant_id,id),
 FOREIGN KEY(tenant_id,structure_id) REFERENCES finance.fee_structure(tenant_id,id),
 FOREIGN KEY(tenant_id,head_id) REFERENCES finance.fee_head(tenant_id,id)
);
CREATE TABLE finance.fee_account (
 tenant_id uuid NOT NULL,id uuid NOT NULL,enrollment_id uuid NOT NULL,currency char(3) NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,enrollment_id),UNIQUE(tenant_id,id,currency),
 FOREIGN KEY(tenant_id,enrollment_id) REFERENCES student.enrollment(tenant_id,id)
);
CREATE TABLE finance.demand (
 tenant_id uuid NOT NULL,id uuid NOT NULL,account_id uuid NOT NULL,installment_id uuid NOT NULL,
 amount numeric(19,4) NOT NULL CHECK(amount>0),due_on date NOT NULL,
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,account_id,installment_id),UNIQUE(tenant_id,id,account_id),
 FOREIGN KEY(tenant_id,account_id) REFERENCES finance.fee_account(tenant_id,id),
 FOREIGN KEY(tenant_id,installment_id) REFERENCES finance.installment(tenant_id,id)
);
CREATE TABLE finance.payment (
 tenant_id uuid NOT NULL,id uuid NOT NULL,account_id uuid NOT NULL,currency char(3) NOT NULL,
 amount numeric(19,4) NOT NULL CHECK(amount>0),idempotency_key text NOT NULL,
 provider text NOT NULL,provider_account text NOT NULL,provider_reference text,
 status text NOT NULL CHECK(status IN ('PENDING','SETTLED','FAILED')),created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,idempotency_key),UNIQUE(tenant_id,id,account_id),
 UNIQUE(tenant_id,provider,provider_account,provider_reference),
 FOREIGN KEY(tenant_id,account_id,currency) REFERENCES finance.fee_account(tenant_id,id,currency)
);
CREATE TABLE finance.allocation (
 tenant_id uuid NOT NULL,payment_id uuid NOT NULL,demand_id uuid NOT NULL,account_id uuid NOT NULL,
 amount numeric(19,4) NOT NULL CHECK(amount>0),PRIMARY KEY(tenant_id,payment_id,demand_id),
 FOREIGN KEY(tenant_id,payment_id,account_id) REFERENCES finance.payment(tenant_id,id,account_id),
 FOREIGN KEY(tenant_id,demand_id,account_id) REFERENCES finance.demand(tenant_id,id,account_id)
);
CREATE TABLE finance.receipt (
 tenant_id uuid NOT NULL,id uuid NOT NULL,payment_id uuid NOT NULL,receipt_no text NOT NULL,issued_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,payment_id),UNIQUE(tenant_id,receipt_no),
 FOREIGN KEY(tenant_id,payment_id) REFERENCES finance.payment(tenant_id,id)
);
CREATE TABLE finance.refund_request (
 tenant_id uuid NOT NULL,id uuid NOT NULL,payment_id uuid NOT NULL,amount numeric(19,4) NOT NULL CHECK(amount>0),
 requested_by uuid NOT NULL,approved_by uuid,status text NOT NULL CHECK(status IN ('REQUESTED','APPROVED','REJECTED','SETTLED','FAILED')),
 CHECK(approved_by IS NULL OR approved_by<>requested_by),
 CHECK(status NOT IN ('APPROVED','SETTLED') OR approved_by IS NOT NULL),
 PRIMARY KEY(tenant_id,id),
 FOREIGN KEY(tenant_id,payment_id) REFERENCES finance.payment(tenant_id,id),
 FOREIGN KEY(tenant_id,requested_by) REFERENCES iam.membership(tenant_id,id),
 FOREIGN KEY(tenant_id,approved_by) REFERENCES iam.membership(tenant_id,id)
);
DO $$ DECLARE t regclass; BEGIN FOREACH t IN ARRAY ARRAY['finance.fee_head','finance.fee_structure','finance.installment','finance.fee_account','finance.demand','finance.payment','finance.allocation','finance.receipt','finance.refund_request']::regclass[] LOOP
EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
END LOOP; END $$;
