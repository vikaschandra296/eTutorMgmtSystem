CREATE SCHEMA library;
CREATE TABLE library.category (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id), id uuid NOT NULL,
 code text NOT NULL CHECK(length(trim(code))>0), name text NOT NULL CHECK(length(trim(name))>0),
 PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,code)
);
CREATE TABLE library.title (
 tenant_id uuid NOT NULL,id uuid NOT NULL,category_id uuid NOT NULL,
 title text NOT NULL CHECK(length(trim(title))>0),isbn text,author text,publisher text,
 PRIMARY KEY(tenant_id,id), FOREIGN KEY(tenant_id,category_id) REFERENCES library.category(tenant_id,id),
 UNIQUE(tenant_id,isbn)
);
CREATE TABLE library.copy (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,title_id uuid NOT NULL,
 accession_no text NOT NULL CHECK(length(trim(accession_no))>0),
 condition text NOT NULL CHECK(condition IN ('GOOD','DAMAGED','LOST','WITHDRAWN')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,branch_id,accession_no),UNIQUE(tenant_id,id,branch_id),
 FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id),
 FOREIGN KEY(tenant_id,title_id) REFERENCES library.title(tenant_id,id)
);
CREATE TABLE library.policy (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,
 code text NOT NULL,max_loans integer NOT NULL CHECK(max_loans>0),
 loan_days integer NOT NULL CHECK(loan_days>0),max_renewals integer NOT NULL CHECK(max_renewals>=0),
 daily_fine numeric(19,4) NOT NULL CHECK(daily_fine>=0),currency char(3) NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,id,branch_id),UNIQUE(tenant_id,branch_id,code),
 FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id)
);
CREATE TABLE library.member (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,policy_id uuid NOT NULL,
 student_id uuid,employee_id uuid,status text NOT NULL CHECK(status IN ('ACTIVE','SUSPENDED','CLOSED')),
 CHECK(num_nonnulls(student_id,employee_id)=1),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,id,branch_id),
 UNIQUE(tenant_id,branch_id,student_id),UNIQUE(tenant_id,branch_id,employee_id),
 FOREIGN KEY(tenant_id,policy_id,branch_id) REFERENCES library.policy(tenant_id,id,branch_id),
 FOREIGN KEY(tenant_id,student_id) REFERENCES student.person(tenant_id,id),
 FOREIGN KEY(tenant_id,employee_id) REFERENCES hr.employee(tenant_id,id)
);
CREATE TABLE library.loan (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,copy_id uuid NOT NULL,member_id uuid NOT NULL,
 issued_at timestamptz NOT NULL,due_at timestamptz NOT NULL,closed_at timestamptz,
 status text NOT NULL CHECK(status IN ('OPEN','RETURNED','LOST')),
 renewal_count integer NOT NULL DEFAULT 0 CHECK(renewal_count>=0),
 CHECK(due_at>issued_at),CHECK(closed_at IS NULL OR closed_at>=issued_at),
 CHECK((status='OPEN')=(closed_at IS NULL)),
 PRIMARY KEY(tenant_id,id),
 FOREIGN KEY(tenant_id,copy_id,branch_id) REFERENCES library.copy(tenant_id,id,branch_id),
 FOREIGN KEY(tenant_id,member_id,branch_id) REFERENCES library.member(tenant_id,id,branch_id)
);
CREATE UNIQUE INDEX library_open_copy ON library.loan(tenant_id,copy_id) WHERE status='OPEN';
CREATE INDEX library_member_loans ON library.loan(tenant_id,member_id,status);
CREATE TABLE library.reservation (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,title_id uuid NOT NULL,member_id uuid NOT NULL,
 requested_at timestamptz NOT NULL DEFAULT now(),status text NOT NULL CHECK(status IN ('WAITING','FULFILLED','CANCELLED','EXPIRED')),
 PRIMARY KEY(tenant_id,id),
 FOREIGN KEY(tenant_id,title_id) REFERENCES library.title(tenant_id,id),
 FOREIGN KEY(tenant_id,member_id,branch_id) REFERENCES library.member(tenant_id,id,branch_id)
);
CREATE UNIQUE INDEX library_waiting_reservation ON library.reservation(tenant_id,branch_id,title_id,member_id) WHERE status='WAITING';
CREATE INDEX library_reservation_queue ON library.reservation(tenant_id,branch_id,title_id,requested_at,id) WHERE status='WAITING';
CREATE TABLE library.fine (
 tenant_id uuid NOT NULL,id uuid NOT NULL,loan_id uuid NOT NULL,
 kind text NOT NULL CHECK(kind IN ('OVERDUE','DAMAGE','LOSS')),
 amount numeric(19,4) NOT NULL CHECK(amount>0),currency char(3) NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 status text NOT NULL CHECK(status IN ('ASSESSED','WAIVED','SETTLED')),settlement_reference text,
 CHECK(status<>'SETTLED' OR nullif(trim(settlement_reference),'') IS NOT NULL),
 PRIMARY KEY(tenant_id,id),FOREIGN KEY(tenant_id,loan_id) REFERENCES library.loan(tenant_id,id)
);
CREATE TABLE library.stock_check (
 tenant_id uuid NOT NULL,id uuid NOT NULL,copy_id uuid NOT NULL,actor_id uuid NOT NULL,
 checked_at timestamptz NOT NULL DEFAULT now(),outcome text NOT NULL CHECK(outcome IN ('FOUND','MISSING','DAMAGED')),
 notes text,PRIMARY KEY(tenant_id,id),
 FOREIGN KEY(tenant_id,copy_id) REFERENCES library.copy(tenant_id,id),
 FOREIGN KEY(tenant_id,actor_id) REFERENCES iam.membership(tenant_id,id)
);
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['library.category','library.title','library.copy','library.policy','library.member','library.loan','library.reservation','library.fine','library.stock_check']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
