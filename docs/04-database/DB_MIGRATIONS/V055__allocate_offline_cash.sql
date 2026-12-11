CREATE TABLE finance.offline_cash_allocation_config (
    tenant_id uuid NOT NULL,
    branch_id uuid NOT NULL,
    fee_head_id uuid NOT NULL,
    currency char(3) NOT NULL,
    ledger_account_id uuid NOT NULL,
    PRIMARY KEY (tenant_id,branch_id,fee_head_id,currency),
    FOREIGN KEY (tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id),
    FOREIGN KEY (tenant_id,fee_head_id) REFERENCES finance.fee_head(tenant_id,id),
    FOREIGN KEY (tenant_id,ledger_account_id,currency) REFERENCES finance.ledger_account(tenant_id,id,currency)
);

CREATE TABLE finance.offline_cash_allocation_request (
    tenant_id uuid NOT NULL,
    id uuid NOT NULL,
    payment_id uuid NOT NULL,
    demand_id uuid NOT NULL,
    account_id uuid NOT NULL,
    amount numeric(19,4) NOT NULL CHECK (amount > 0),
    effective_on date NOT NULL,
    requested_by uuid NOT NULL,
    requested_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    approved_by uuid,
    approved_at timestamptz,
    journal_id uuid,
    PRIMARY KEY (tenant_id,id),
    UNIQUE (tenant_id,journal_id),
    FOREIGN KEY (tenant_id,payment_id) REFERENCES finance.offline_collection(tenant_id,payment_id),
    FOREIGN KEY (tenant_id,payment_id,account_id) REFERENCES finance.payment(tenant_id,id,account_id),
    FOREIGN KEY (tenant_id,demand_id,account_id) REFERENCES finance.demand(tenant_id,id,account_id),
    FOREIGN KEY (tenant_id,requested_by) REFERENCES iam.membership(tenant_id,id),
    FOREIGN KEY (tenant_id,approved_by) REFERENCES iam.membership(tenant_id,id),
    FOREIGN KEY (tenant_id,journal_id) REFERENCES finance.journal(tenant_id,id),
    CHECK ((approved_by IS NULL AND approved_at IS NULL AND journal_id IS NULL)
        OR (approved_by IS NOT NULL AND approved_at IS NOT NULL AND journal_id IS NOT NULL
            AND approved_by <> requested_by))
);

ALTER TABLE finance.offline_cash_allocation_config ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.offline_cash_allocation_config FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON finance.offline_cash_allocation_config
    USING (tenant_id = nullif(current_setting('app.tenant_id',true),'')::uuid)
    WITH CHECK (tenant_id = nullif(current_setting('app.tenant_id',true),'')::uuid);
ALTER TABLE finance.offline_cash_allocation_request ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.offline_cash_allocation_request FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON finance.offline_cash_allocation_request
    USING (tenant_id = nullif(current_setting('app.tenant_id',true),'')::uuid)
    WITH CHECK (tenant_id = nullif(current_setting('app.tenant_id',true),'')::uuid);

CREATE ROLE etutor_cash_allocator NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA finance TO etutor_cash_allocator;
GRANT USAGE ON SCHEMA iam TO etutor_cash_allocator;
GRANT SELECT (tenant_id,branch_id,membership_id) ON iam.branch_grant TO etutor_cash_allocator;
GRANT SELECT (tenant_id,payment_id,branch_id,journal_id) ON finance.offline_collection TO etutor_cash_allocator;
GRANT SELECT (tenant_id,id,account_id,status,currency,amount) ON finance.payment TO etutor_cash_allocator;
GRANT SELECT (tenant_id,id,account_id,installment_id,amount) ON finance.demand TO etutor_cash_allocator;
GRANT SELECT (tenant_id,id), UPDATE (currency) ON finance.fee_account TO etutor_cash_allocator;
GRANT SELECT (tenant_id,id,head_id) ON finance.installment TO etutor_cash_allocator;
GRANT SELECT (tenant_id,id,kind) ON finance.fee_head TO etutor_cash_allocator;
GRANT SELECT ON finance.offline_cash_allocation_config TO etutor_cash_allocator;
GRANT SELECT (tenant_id,id,currency,kind) ON finance.ledger_account TO etutor_cash_allocator;
GRANT SELECT (tenant_id,id,payment_id,demand_id,account_id,amount,effective_on,requested_by,journal_id),
    INSERT (tenant_id,id,payment_id,demand_id,account_id,amount,effective_on,requested_by),
    UPDATE (approved_by,approved_at,journal_id) ON finance.offline_cash_allocation_request TO etutor_cash_allocator;
GRANT INSERT (tenant_id,payment_id,demand_id,account_id,amount) ON finance.allocation TO etutor_cash_allocator;
GRANT SELECT (tenant_id,id,status,effective_on), INSERT (tenant_id,id,currency,reference,effective_on,created_by),
    UPDATE (posted_by,posted_at,status) ON finance.journal TO etutor_cash_allocator;
GRANT SELECT (tenant_id,journal_id,line_no,account_id,currency,debit,credit),
    INSERT (tenant_id,journal_id,line_no,account_id,currency,debit,credit) ON finance.journal_line TO etutor_cash_allocator;

CREATE FUNCTION finance.request_offline_cash_allocation(
    target_payment uuid, target_branch uuid, target_demand uuid, maker uuid, requested_amount numeric, effective_date date
) RETURNS TABLE(request_id uuid, currency text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    tenant uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    request_id_value uuid := gen_random_uuid();
    fee_account uuid;
    payment_currency char(3);
    payment_status text;
    payment_amount numeric;
    demand_amount numeric;
    posted_on date;
BEGIN
    IF requested_amount IS NULL OR requested_amount <= 0 OR requested_amount > 999999999999999.9999
       OR requested_amount <> trunc(requested_amount,4) OR effective_date IS NULL THEN
        RAISE EXCEPTION 'Invalid allocation request' USING ERRCODE='22023';
    END IF;

    SELECT p.account_id,p.currency,p.status,p.amount,d.amount,j.effective_on
    INTO fee_account,payment_currency,payment_status,payment_amount,demand_amount,posted_on
    FROM finance.offline_collection c
    JOIN finance.payment p ON p.tenant_id=c.tenant_id AND p.id=c.payment_id
    JOIN finance.demand d ON d.tenant_id=p.tenant_id AND d.account_id=p.account_id AND d.id=target_demand
    LEFT JOIN finance.journal j ON j.tenant_id=c.tenant_id AND j.id=c.journal_id AND j.status='POSTED'
    WHERE c.tenant_id=tenant AND c.payment_id=target_payment AND c.branch_id=target_branch
      AND EXISTS (
          SELECT 1 FROM iam.branch_grant b
          WHERE b.tenant_id=tenant AND b.branch_id=target_branch AND b.membership_id=maker
      );
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Payment or demand unavailable' USING ERRCODE='P0002';
    END IF;
    IF payment_status <> 'SETTLED' OR posted_on IS NULL OR effective_date < posted_on
       OR requested_amount > least(payment_amount,demand_amount) THEN
        RAISE EXCEPTION 'Payment or demand cannot be allocated' USING ERRCODE='23514';
    END IF;

    INSERT INTO finance.offline_cash_allocation_request(
        tenant_id,id,payment_id,demand_id,account_id,amount,effective_on,requested_by)
    VALUES (tenant,request_id_value,target_payment,target_demand,fee_account,requested_amount,effective_date,maker);

    RETURN QUERY SELECT request_id_value,payment_currency::text;
END;
$$;

CREATE FUNCTION finance.approve_offline_cash_allocation(target_request uuid, target_branch uuid, checker uuid)
RETURNS TABLE(payment_id uuid, demand_id uuid, journal_id uuid, amount numeric, currency text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    tenant uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    request_data record;
    destination_account uuid;
    posted_journal uuid := gen_random_uuid();
BEGIN
    SELECT r.payment_id,r.demand_id,r.account_id,r.amount,r.effective_on,r.requested_by,r.journal_id,
           p.currency,p.status,j.effective_on AS posted_on,l.account_id AS unapplied_account,
           i.head_id,h.kind AS fee_kind
    INTO request_data
    FROM finance.offline_cash_allocation_request r
    JOIN finance.offline_collection c ON c.tenant_id=r.tenant_id AND c.payment_id=r.payment_id
    JOIN finance.payment p ON p.tenant_id=c.tenant_id AND p.id=c.payment_id
    JOIN finance.demand d ON d.tenant_id=r.tenant_id AND d.id=r.demand_id
    JOIN finance.installment i ON i.tenant_id=d.tenant_id AND i.id=d.installment_id
    JOIN finance.fee_head h ON h.tenant_id=i.tenant_id AND h.id=i.head_id
    JOIN finance.journal j ON j.tenant_id=c.tenant_id AND j.id=c.journal_id AND j.status='POSTED'
    JOIN finance.journal_line l ON l.tenant_id=j.tenant_id AND l.journal_id=j.id
      AND l.line_no=2 AND l.currency=p.currency AND l.credit=p.amount
    JOIN finance.fee_account f ON f.tenant_id=r.tenant_id AND f.id=r.account_id
    WHERE r.tenant_id=tenant AND r.id=target_request AND c.branch_id=target_branch
      AND EXISTS (
          SELECT 1 FROM iam.branch_grant b
          WHERE b.tenant_id=tenant AND b.branch_id=target_branch AND b.membership_id=checker
      )
    FOR UPDATE OF f,r;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Allocation request unavailable' USING ERRCODE='P0002';
    END IF;
    IF request_data.requested_by = checker THEN
        RAISE EXCEPTION 'Independent allocation approval is required' USING ERRCODE='P1001';
    END IF;
    IF request_data.journal_id IS NOT NULL OR request_data.status <> 'SETTLED'
       OR request_data.effective_on < request_data.posted_on THEN
        RAISE EXCEPTION 'Allocation cannot be posted' USING ERRCODE='23514';
    END IF;

    SELECT c.ledger_account_id INTO destination_account
    FROM finance.offline_cash_allocation_config c
    JOIN finance.ledger_account a ON a.tenant_id=c.tenant_id AND a.id=c.ledger_account_id
      AND a.currency=c.currency
      AND a.kind=CASE request_data.fee_kind WHEN 'DEPOSIT' THEN 'LIABILITY' ELSE 'REVENUE' END
    WHERE c.tenant_id=tenant AND c.branch_id=target_branch AND c.fee_head_id=request_data.head_id
      AND c.currency=request_data.currency AND c.ledger_account_id<>request_data.unapplied_account;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Fee head posting account is not configured' USING ERRCODE='23514';
    END IF;

    -- Existing financial guard serializes aggregate checks against allocations, refunds and scholarship credits.
    INSERT INTO finance.allocation(tenant_id,payment_id,demand_id,account_id,amount)
    VALUES (tenant,request_data.payment_id,request_data.demand_id,request_data.account_id,request_data.amount);
    INSERT INTO finance.journal(tenant_id,id,currency,reference,effective_on,created_by)
    VALUES (tenant,posted_journal,request_data.currency,'offline-cash-allocation:'||target_request::text,
            request_data.effective_on,request_data.requested_by);
    INSERT INTO finance.journal_line(tenant_id,journal_id,line_no,account_id,currency,debit,credit)
    VALUES (tenant,posted_journal,1,request_data.unapplied_account,request_data.currency,request_data.amount,0),
           (tenant,posted_journal,2,destination_account,request_data.currency,0,request_data.amount);
    UPDATE finance.journal j SET status='POSTED',posted_by=checker,posted_at=clock_timestamp()
    WHERE j.tenant_id=tenant AND j.id=posted_journal;
    UPDATE finance.offline_cash_allocation_request r
    SET approved_by=checker,approved_at=clock_timestamp(),journal_id=posted_journal
    WHERE r.tenant_id=tenant AND r.id=target_request;

    RETURN QUERY SELECT request_data.payment_id,request_data.demand_id,posted_journal,
                        request_data.amount,request_data.currency::text;
END;
$$;

ALTER FUNCTION finance.request_offline_cash_allocation(uuid,uuid,uuid,uuid,numeric,date) OWNER TO etutor_cash_allocator;
ALTER FUNCTION finance.approve_offline_cash_allocation(uuid,uuid,uuid) OWNER TO etutor_cash_allocator;
REVOKE CREATE ON SCHEMA finance FROM etutor_cash_allocator;
REVOKE ALL ON FUNCTION finance.request_offline_cash_allocation(uuid,uuid,uuid,uuid,numeric,date),
    finance.approve_offline_cash_allocation(uuid,uuid,uuid) FROM PUBLIC;
