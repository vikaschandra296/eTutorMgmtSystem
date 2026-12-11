CREATE TABLE finance.offline_cash_posting_config (
    tenant_id uuid NOT NULL,
    branch_id uuid NOT NULL,
    currency char(3) NOT NULL,
    cash_account_id uuid NOT NULL,
    unapplied_account_id uuid NOT NULL,
    PRIMARY KEY (tenant_id,branch_id,currency),
    CHECK (cash_account_id <> unapplied_account_id),
    FOREIGN KEY (tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id),
    FOREIGN KEY (tenant_id,cash_account_id,currency) REFERENCES finance.ledger_account(tenant_id,id,currency),
    FOREIGN KEY (tenant_id,unapplied_account_id,currency) REFERENCES finance.ledger_account(tenant_id,id,currency)
);
ALTER TABLE finance.offline_cash_posting_config ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.offline_cash_posting_config FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON finance.offline_cash_posting_config
    USING (tenant_id = nullif(current_setting('app.tenant_id',true),'')::uuid)
    WITH CHECK (tenant_id = nullif(current_setting('app.tenant_id',true),'')::uuid);

ALTER TABLE finance.offline_collection
    ADD COLUMN approved_by uuid,
    ADD COLUMN approved_at timestamptz,
    ADD COLUMN journal_id uuid,
    ADD CONSTRAINT offline_collection_approval_check CHECK (
        (approved_by IS NULL AND approved_at IS NULL AND journal_id IS NULL)
        OR (approved_by IS NOT NULL AND approved_at IS NOT NULL AND journal_id IS NOT NULL
            AND approved_by <> recorded_by)
    ),
    ADD UNIQUE (tenant_id,journal_id),
    ADD FOREIGN KEY (tenant_id,approved_by) REFERENCES iam.membership(tenant_id,id),
    ADD FOREIGN KEY (tenant_id,journal_id) REFERENCES finance.journal(tenant_id,id);

CREATE TABLE finance.offline_cash_receipt_counter (
    tenant_id uuid PRIMARY KEY REFERENCES platform.tenant(id),
    last_number bigint NOT NULL CHECK (last_number > 0)
);
ALTER TABLE finance.offline_cash_receipt_counter ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.offline_cash_receipt_counter FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON finance.offline_cash_receipt_counter
    USING (tenant_id = nullif(current_setting('app.tenant_id',true),'')::uuid)
    WITH CHECK (tenant_id = nullif(current_setting('app.tenant_id',true),'')::uuid);

-- Reserve the OFFLINE-CASH- prefix and continue any existing numeric series.
INSERT INTO finance.offline_cash_receipt_counter (tenant_id,last_number)
SELECT tenant_id,max(substring(receipt_no FROM '^OFFLINE-CASH-([1-9][0-9]{0,18})$')::bigint)
FROM finance.receipt WHERE receipt_no ~ '^OFFLINE-CASH-[1-9][0-9]{0,18}$'
GROUP BY tenant_id;

CREATE ROLE etutor_offline_cash_poster NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA finance TO etutor_offline_cash_poster;
GRANT USAGE ON SCHEMA iam,integration TO etutor_offline_cash_poster;
GRANT SELECT (tenant_id,branch_id,membership_id) ON iam.branch_grant TO etutor_offline_cash_poster;
GRANT SELECT ON finance.offline_cash_posting_config TO etutor_offline_cash_poster;
GRANT SELECT (tenant_id,id,currency,kind) ON finance.ledger_account TO etutor_offline_cash_poster;
GRANT SELECT (tenant_id,id,account_id,currency,amount,provider,status), UPDATE (status)
    ON finance.payment TO etutor_offline_cash_poster;
GRANT SELECT (tenant_id,payment_id,branch_id,recorded_by,approved_by),
    UPDATE (approved_by,approved_at,journal_id) ON finance.offline_collection TO etutor_offline_cash_poster;
GRANT SELECT (tenant_id,id,status), INSERT (tenant_id,id,currency,reference,effective_on,created_by),
    UPDATE (posted_by,posted_at,status) ON finance.journal TO etutor_offline_cash_poster;
GRANT SELECT (tenant_id,journal_id,debit,credit),
    INSERT (tenant_id,journal_id,line_no,account_id,currency,debit,credit) ON finance.journal_line TO etutor_offline_cash_poster;
GRANT SELECT (tenant_id,last_number), INSERT (tenant_id,last_number), UPDATE (last_number)
    ON finance.offline_cash_receipt_counter TO etutor_offline_cash_poster;
GRANT INSERT (tenant_id,id,payment_id,receipt_no) ON finance.receipt TO etutor_offline_cash_poster;
GRANT INSERT (tenant_id,event_id,aggregate_id,aggregate_version,event_type,schema_version,payload)
    ON integration.outbox TO etutor_offline_cash_poster;

CREATE FUNCTION finance.approve_offline_cash(
    target_payment uuid, target_branch uuid, checker_membership uuid, effective_date date
) RETURNS TABLE(journal_id uuid, receipt_id uuid, receipt_number text, amount numeric, currency text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    tenant uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    maker uuid;
    preceding_checker uuid;
    payment_status text;
    payment_amount numeric(19,4);
    payment_currency char(3);
    cash_account uuid;
    unapplied_account uuid;
    posted_journal uuid := gen_random_uuid();
    issued_receipt uuid := gen_random_uuid();
    next_number bigint;
    issued_number text;
BEGIN
    IF effective_date IS NULL THEN
        RAISE EXCEPTION 'Accounting date is required' USING ERRCODE='22023';
    END IF;

    SELECT p.status,p.amount,p.currency,c.recorded_by,c.approved_by
    INTO payment_status,payment_amount,payment_currency,maker,preceding_checker
    FROM finance.offline_collection c
    JOIN finance.payment p ON p.tenant_id=c.tenant_id AND p.id=c.payment_id AND p.provider='OFFLINE_CASH'
    WHERE c.tenant_id=tenant AND c.payment_id=target_payment AND c.branch_id=target_branch
      AND EXISTS (
          SELECT 1 FROM iam.branch_grant b
          WHERE b.tenant_id=tenant AND b.branch_id=target_branch AND b.membership_id=checker_membership
      )
    FOR UPDATE OF p;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Offline collection unavailable' USING ERRCODE='P0002';
    END IF;
    IF maker = checker_membership THEN
        RAISE EXCEPTION 'Independent approval is required' USING ERRCODE='P1001';
    END IF;
    IF payment_status <> 'PENDING' OR preceding_checker IS NOT NULL THEN
        RAISE EXCEPTION 'Offline collection is no longer pending' USING ERRCODE='23514';
    END IF;

    SELECT c.cash_account_id,c.unapplied_account_id INTO cash_account,unapplied_account
    FROM finance.offline_cash_posting_config c
    JOIN finance.ledger_account a ON a.tenant_id=c.tenant_id AND a.id=c.cash_account_id
      AND a.currency=c.currency AND a.kind='ASSET'
    JOIN finance.ledger_account l ON l.tenant_id=c.tenant_id AND l.id=c.unapplied_account_id
      AND l.currency=c.currency AND l.kind='LIABILITY'
    WHERE c.tenant_id=tenant AND c.branch_id=target_branch AND c.currency=payment_currency;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Offline cash posting accounts are not configured' USING ERRCODE='23514';
    END IF;

    UPDATE finance.payment p SET status='SETTLED' WHERE p.tenant_id=tenant AND p.id=target_payment;
    INSERT INTO finance.journal(tenant_id,id,currency,reference,effective_on,created_by)
    VALUES (tenant,posted_journal,payment_currency,'offline-cash:'||target_payment::text,effective_date,maker);
    INSERT INTO finance.journal_line(tenant_id,journal_id,line_no,account_id,currency,debit,credit)
    VALUES (tenant,posted_journal,1,cash_account,payment_currency,payment_amount,0),
           (tenant,posted_journal,2,unapplied_account,payment_currency,0,payment_amount);
    UPDATE finance.journal j SET status='POSTED',posted_by=checker_membership,posted_at=clock_timestamp()
    WHERE j.tenant_id=tenant AND j.id=posted_journal;

    INSERT INTO finance.offline_cash_receipt_counter AS c (tenant_id,last_number)
    VALUES(tenant,1) ON CONFLICT (tenant_id) DO UPDATE SET last_number=c.last_number+1
    RETURNING last_number INTO next_number;
    issued_number := 'OFFLINE-CASH-'||next_number::text;
    INSERT INTO finance.receipt(tenant_id,id,payment_id,receipt_no)
    VALUES (tenant,issued_receipt,target_payment,issued_number);
    UPDATE finance.offline_collection c
    SET approved_by=checker_membership,approved_at=clock_timestamp(),journal_id=posted_journal
    WHERE c.tenant_id=tenant AND c.payment_id=target_payment;

    INSERT INTO integration.outbox(tenant_id,event_id,aggregate_id,aggregate_version,event_type,schema_version,payload)
    VALUES (tenant,gen_random_uuid(),target_payment,1,'PaymentPosted',1,
            jsonb_build_object('paymentId',target_payment,'branchId',target_branch,'journalId',posted_journal,
                               'receiptId',issued_receipt,'amount',payment_amount::text,'currency',payment_currency::text));
    RETURN QUERY SELECT posted_journal,issued_receipt,issued_number,payment_amount,payment_currency::text;
END;
$$;

ALTER FUNCTION finance.approve_offline_cash(uuid,uuid,uuid,date) OWNER TO etutor_offline_cash_poster;
REVOKE CREATE ON SCHEMA finance FROM etutor_offline_cash_poster;
REVOKE ALL ON FUNCTION finance.approve_offline_cash(uuid,uuid,uuid,date) FROM PUBLIC;
