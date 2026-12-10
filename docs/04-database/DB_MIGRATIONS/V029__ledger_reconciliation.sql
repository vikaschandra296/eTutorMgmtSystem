-- V029: double-entry ledger foundation.
CREATE TABLE finance.ledger_account (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),id uuid NOT NULL,code text NOT NULL CHECK(trim(code)<>''),name text NOT NULL CHECK(trim(name)<>''),kind text NOT NULL CHECK(kind IN ('ASSET','LIABILITY','EQUITY','REVENUE','EXPENSE')),currency char(3) NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,code,currency),UNIQUE(tenant_id,id,currency)
);
CREATE TABLE finance.journal (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),id uuid NOT NULL,currency char(3) NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),reference text NOT NULL CHECK(trim(reference)<>''),effective_on date NOT NULL,created_by uuid NOT NULL,posted_by uuid,posted_at timestamptz,status text NOT NULL DEFAULT 'DRAFT' CHECK(status IN ('DRAFT','POSTED')),reverses_id uuid,
 CHECK(posted_by IS NULL OR posted_by<>created_by),CHECK((status='POSTED')=(posted_by IS NOT NULL AND posted_at IS NOT NULL)),CHECK(reverses_id IS NULL OR reverses_id<>id),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,reference),UNIQUE(tenant_id,id,currency),UNIQUE(tenant_id,reverses_id),
 FOREIGN KEY(tenant_id,reverses_id,currency) REFERENCES finance.journal(tenant_id,id,currency),
 FOREIGN KEY(tenant_id,created_by) REFERENCES iam.membership(tenant_id,id),FOREIGN KEY(tenant_id,posted_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE finance.journal_line (
 tenant_id uuid NOT NULL,journal_id uuid NOT NULL,line_no integer NOT NULL CHECK(line_no>0),account_id uuid NOT NULL,currency char(3) NOT NULL,debit numeric(19,4) NOT NULL DEFAULT 0,credit numeric(19,4) NOT NULL DEFAULT 0,
 CHECK((debit>0 AND credit=0) OR (credit>0 AND debit=0)),
 PRIMARY KEY(tenant_id,journal_id,line_no),FOREIGN KEY(tenant_id,journal_id,currency) REFERENCES finance.journal(tenant_id,id,currency),FOREIGN KEY(tenant_id,account_id,currency) REFERENCES finance.ledger_account(tenant_id,id,currency)
);
CREATE FUNCTION finance.guard_journal() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE balance numeric; lines bigint;
BEGIN
 IF TG_OP='DELETE' THEN
  IF OLD.status='POSTED' THEN RAISE EXCEPTION 'Posted journal is immutable' USING ERRCODE='23514'; END IF;
  RETURN OLD;
 END IF;
 IF TG_OP='UPDATE' THEN
  IF OLD.status='POSTED' THEN RAISE EXCEPTION 'Posted journal is immutable' USING ERRCODE='23514'; END IF;
 END IF;
 IF NEW.status='POSTED' THEN
  SELECT count(*),coalesce(sum(debit-credit),0) INTO lines,balance FROM finance.journal_line WHERE tenant_id=NEW.tenant_id AND journal_id=NEW.id;
  IF lines<2 OR balance<>0 THEN RAISE EXCEPTION 'Journal must balance' USING ERRCODE='23514'; END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER journal_guard BEFORE INSERT OR UPDATE OR DELETE ON finance.journal FOR EACH ROW EXECUTE FUNCTION finance.guard_journal();
CREATE FUNCTION finance.guard_journal_line() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE st text;
BEGIN
 IF TG_OP<>'INSERT' THEN
  SELECT status INTO st FROM finance.journal WHERE tenant_id=OLD.tenant_id AND id=OLD.journal_id FOR UPDATE;
  IF st='POSTED' THEN RAISE EXCEPTION 'Posted lines are immutable' USING ERRCODE='23514'; END IF;
 END IF;
 IF TG_OP<>'DELETE' THEN
  IF TG_OP='UPDATE' THEN
   IF (NEW.tenant_id,NEW.journal_id) IS DISTINCT FROM (OLD.tenant_id,OLD.journal_id) THEN RAISE EXCEPTION 'Cannot move journal line' USING ERRCODE='23514'; END IF;
  END IF;
  SELECT status INTO st FROM finance.journal WHERE tenant_id=NEW.tenant_id AND id=NEW.journal_id FOR UPDATE;
  IF st='POSTED' THEN RAISE EXCEPTION 'Posted lines are immutable' USING ERRCODE='23514'; END IF;
  RETURN NEW;
 END IF;
 RETURN OLD;
END $$;
CREATE TRIGGER journal_line_guard BEFORE INSERT OR UPDATE OR DELETE ON finance.journal_line FOR EACH ROW EXECUTE FUNCTION finance.guard_journal_line();
CREATE TABLE finance.reconciliation_item (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),id uuid NOT NULL,provider text NOT NULL CHECK(trim(provider)<>''),provider_account text NOT NULL,external_reference text NOT NULL CHECK(trim(external_reference)<>''),currency char(3) NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),amount numeric(19,4) NOT NULL CHECK(amount>0),received_at timestamptz NOT NULL,payment_id uuid,status text NOT NULL DEFAULT 'UNMATCHED' CHECK(status IN ('UNMATCHED','MATCHED','EXCEPTION')),
 CHECK(status<>'MATCHED' OR payment_id IS NOT NULL),PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,provider,provider_account,external_reference),FOREIGN KEY(tenant_id,payment_id) REFERENCES finance.payment(tenant_id,id)
);
CREATE INDEX reconciliation_status ON finance.reconciliation_item(tenant_id,status,received_at);
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['finance.ledger_account','finance.journal','finance.journal_line','finance.reconciliation_item']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
