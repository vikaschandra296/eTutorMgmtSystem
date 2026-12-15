CREATE TABLE finance.fee_relief (
    tenant_id uuid NOT NULL, id uuid NOT NULL DEFAULT gen_random_uuid(),
    branch_id uuid NOT NULL, account_id uuid NOT NULL, demand_id uuid NOT NULL,
    category text NOT NULL CHECK (category IN ('CONCESSION','DISCOUNT','SCHOLARSHIP')),
    basis text NOT NULL CHECK (basis IN ('FIXED','PERCENT')),
    request_value numeric(19,4) NOT NULL CHECK (request_value>0 AND (basis='FIXED' OR request_value<=100)),
    amount numeric(19,4) NOT NULL CHECK (amount>0),
    reason text NOT NULL CHECK (length(btrim(reason)) BETWEEN 1 AND 250),
    requested_by uuid NOT NULL, requested_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    state text NOT NULL DEFAULT 'PENDING' CHECK (state IN ('PENDING','APPROVED','REJECTED')),
    decided_by uuid, decided_at timestamptz,
    PRIMARY KEY (tenant_id,id),
    FOREIGN KEY (tenant_id,demand_id,account_id) REFERENCES finance.demand(tenant_id,id,account_id),
    FOREIGN KEY (tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id),
    FOREIGN KEY (tenant_id,requested_by) REFERENCES iam.membership(tenant_id,id),
    FOREIGN KEY (tenant_id,decided_by) REFERENCES iam.membership(tenant_id,id),
    CHECK (requested_by<>decided_by),
    CHECK ((state='PENDING' AND decided_by IS NULL AND decided_at IS NULL)
        OR (state<>'PENDING' AND decided_by IS NOT NULL AND decided_at IS NOT NULL))
);
CREATE INDEX fee_relief_account ON finance.fee_relief(tenant_id,account_id,demand_id);
CREATE UNIQUE INDEX one_pending_relief ON finance.fee_relief(tenant_id,demand_id,category) WHERE state='PENDING';
ALTER TABLE finance.fee_relief ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.fee_relief FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON finance.fee_relief
    USING (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid)
    WITH CHECK (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid);

CREATE ROLE etutor_relief_writer NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA finance TO etutor_relief_writer;
GRANT USAGE ON SCHEMA iam, platform TO etutor_relief_writer;
GRANT EXECUTE ON FUNCTION platform.active_runtime_tenant() TO etutor_relief_writer;
GRANT SELECT (tenant_id,id,issuer,subject,status) ON iam.membership TO etutor_relief_writer;
GRANT SELECT (tenant_id,role_id,membership_id) ON iam.membership_role TO etutor_relief_writer;
GRANT SELECT (tenant_id,role_id,permission_code) ON iam.role_permission TO etutor_relief_writer;
GRANT SELECT (tenant_id,branch_id,membership_id) ON iam.branch_grant TO etutor_relief_writer;
GRANT USAGE ON SCHEMA student, academic TO etutor_relief_writer;
GRANT SELECT (tenant_id,id,enrollment_id,currency) ON finance.fee_account TO etutor_relief_writer;
GRANT SELECT (tenant_id,id,group_id) ON student.enrollment TO etutor_relief_writer;
GRANT SELECT (tenant_id,id,branch_id) ON academic.learning_group TO etutor_relief_writer;
GRANT SELECT (tenant_id,id,account_id,amount,due_on) ON finance.demand TO etutor_relief_writer;
GRANT SELECT (tenant_id,account_id,demand_id,amount) ON finance.allocation TO etutor_relief_writer;
GRANT UPDATE (currency) ON finance.fee_account TO etutor_relief_writer;
GRANT SELECT, INSERT, UPDATE(state,decided_by,decided_at) ON finance.fee_relief TO etutor_relief_writer;
GRANT SELECT ON finance.fee_relief TO etutor_statement_reader;

CREATE FUNCTION finance.relief_balance(target_branch uuid,target_account uuid,target_demand uuid,
    actor uuid,required_permission text) RETURNS TABLE(gross numeric,remaining numeric)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE tenant uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM iam.membership m
        JOIN iam.membership_role mr ON mr.tenant_id=m.tenant_id AND mr.membership_id=m.id
        JOIN iam.role_permission rp ON rp.tenant_id=mr.tenant_id AND rp.role_id=mr.role_id
        JOIN iam.branch_grant bg ON bg.tenant_id=m.tenant_id AND bg.membership_id=m.id
        WHERE m.tenant_id=tenant AND m.id=actor AND m.status='ACTIVE' AND platform.active_runtime_tenant()
          AND rp.permission_code=required_permission AND bg.branch_id=target_branch
    ) THEN RAISE EXCEPTION 'Permission denied' USING ERRCODE='42501'; END IF;
    -- Cash posting locks the same fee account. Read totals after taking the lock.
    SELECT d.amount INTO gross FROM finance.fee_account f
    JOIN student.enrollment e ON e.tenant_id=f.tenant_id AND e.id=f.enrollment_id
    JOIN academic.learning_group g ON g.tenant_id=e.tenant_id AND g.id=e.group_id
    JOIN finance.demand d ON d.tenant_id=f.tenant_id AND d.account_id=f.id
    WHERE f.tenant_id=tenant AND f.id=target_account AND g.branch_id=target_branch AND d.id=target_demand
    FOR UPDATE OF f;
    IF NOT FOUND THEN RAISE EXCEPTION 'Demand unavailable' USING ERRCODE='23503'; END IF;
    remaining := gross - coalesce((SELECT sum(a.amount) FROM finance.allocation a
        WHERE a.tenant_id=tenant AND a.demand_id=target_demand),0)
        - coalesce((SELECT sum(x.amount) FROM finance.fee_relief x WHERE x.tenant_id=tenant
           AND x.account_id=target_account AND x.demand_id=target_demand AND x.state='APPROVED'),0);
    RETURN NEXT;
END;
$$;

CREATE FUNCTION finance.request_fee_relief(actor uuid,target_branch uuid,target_account uuid,target_demand uuid,
    kind text,method text,requested numeric,explanation text) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE tenant uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    balance record; reduction numeric; request_id uuid;
BEGIN
    SELECT * INTO balance FROM finance.relief_balance(target_branch,target_account,target_demand,actor,'finance.relief.request');
    reduction := CASE WHEN method='PERCENT' THEN round(balance.gross*requested/100,4) ELSE requested END;
    IF reduction<=0 OR reduction>balance.remaining THEN
        RAISE EXCEPTION 'Amount exceeds available balance' USING ERRCODE='23505';
    END IF;
    INSERT INTO finance.fee_relief(tenant_id,branch_id,account_id,demand_id,category,basis,request_value,amount,reason,requested_by)
    VALUES(tenant,target_branch,target_account,target_demand,kind,method,requested,reduction,explanation,actor)
    RETURNING id INTO request_id;
    RETURN request_id;
END;
$$;

CREATE FUNCTION finance.decide_fee_relief(actor uuid,target_branch uuid,target_account uuid,target_request uuid,decision text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE tenant uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    item record; balance record;
BEGIN
    SELECT * INTO item FROM finance.fee_relief x WHERE x.tenant_id=tenant AND x.branch_id=target_branch
        AND x.account_id=target_account AND x.id=target_request FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Request unavailable' USING ERRCODE='23503'; END IF;
    IF item.requested_by=actor THEN RAISE EXCEPTION 'Independent reviewer required' USING ERRCODE='42501'; END IF;
    SELECT * INTO balance FROM finance.relief_balance(target_branch,target_account,item.demand_id,actor,'finance.relief.decide');
    IF item.state<>'PENDING' OR decision NOT IN ('APPROVED','REJECTED')
        OR (decision='APPROVED' AND item.amount>balance.remaining) THEN
        RAISE EXCEPTION 'Request no longer eligible' USING ERRCODE='23505';
    END IF;
    UPDATE finance.fee_relief SET state=decision,decided_by=actor,decided_at=clock_timestamp()
        WHERE tenant_id=tenant AND id=target_request;
    RETURN target_request;
END;
$$;

CREATE FUNCTION finance.guard_relief_balance() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE reduction numeric; original numeric; paid numeric;
BEGIN
    PERFORM 1 FROM finance.fee_account f WHERE f.tenant_id=NEW.tenant_id AND f.id=NEW.account_id FOR UPDATE;
    SELECT sum(x.amount) INTO reduction FROM finance.fee_relief x
        WHERE x.tenant_id=NEW.tenant_id AND x.account_id=NEW.account_id AND x.demand_id=NEW.demand_id AND x.state='APPROVED';
    IF reduction IS NOT NULL THEN
        SELECT d.amount INTO original FROM finance.demand d WHERE d.tenant_id=NEW.tenant_id AND d.id=NEW.demand_id;
        SELECT sum(a.amount) INTO paid FROM finance.allocation a WHERE a.tenant_id=NEW.tenant_id AND a.demand_id=NEW.demand_id;
        IF coalesce(paid,0)+NEW.amount+reduction>original THEN
            RAISE EXCEPTION 'Allocation exceeds adjusted fee' USING ERRCODE='23514';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER a00_enforce_relief_balance BEFORE INSERT ON finance.allocation
    FOR EACH ROW EXECUTE FUNCTION finance.guard_relief_balance();

ALTER FUNCTION finance.relief_balance(uuid,uuid,uuid,uuid,text) OWNER TO etutor_relief_writer;
ALTER FUNCTION finance.request_fee_relief(uuid,uuid,uuid,uuid,text,text,numeric,text) OWNER TO etutor_relief_writer;
ALTER FUNCTION finance.decide_fee_relief(uuid,uuid,uuid,uuid,text) OWNER TO etutor_relief_writer;
ALTER FUNCTION finance.guard_relief_balance() OWNER TO etutor_relief_writer;
REVOKE CREATE ON SCHEMA finance FROM etutor_relief_writer;
REVOKE ALL ON FUNCTION finance.relief_balance(uuid,uuid,uuid,uuid,text),
    finance.request_fee_relief(uuid,uuid,uuid,uuid,text,text,numeric,text),
    finance.decide_fee_relief(uuid,uuid,uuid,uuid,text),finance.guard_relief_balance() FROM PUBLIC;

CREATE OR REPLACE FUNCTION finance.fee_statement(actor_issuer text, actor_subject text, target_branch uuid,
    target_account uuid, after_payment uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    tenant uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    reviewer uuid;
    account_currency text;
    cursor_time timestamptz;
BEGIN
    SELECT m.id INTO reviewer FROM iam.membership m
    WHERE m.tenant_id=tenant AND m.issuer=actor_issuer AND m.subject=actor_subject AND m.status='ACTIVE'
      AND platform.active_runtime_tenant()
      AND EXISTS (
          SELECT 1 FROM iam.membership_role mr JOIN iam.role_permission rp
            ON rp.tenant_id=mr.tenant_id AND rp.role_id=mr.role_id
          WHERE mr.tenant_id=m.tenant_id AND mr.membership_id=m.id
            AND rp.permission_code='finance.offline_collection.approve_allocation'
      );
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Allocation approval permission required' USING ERRCODE='42501';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM iam.branch_grant b
        WHERE b.tenant_id=tenant AND b.membership_id=reviewer AND b.branch_id=target_branch
    ) THEN
        RAISE EXCEPTION 'Branch unavailable' USING ERRCODE='P0002';
    END IF;

    SELECT f.currency::text INTO account_currency
    FROM finance.fee_account f
    JOIN student.enrollment e ON e.tenant_id=f.tenant_id AND e.id=f.enrollment_id
    JOIN academic.learning_group g ON g.tenant_id=e.tenant_id AND g.id=e.group_id
    WHERE f.tenant_id=tenant AND f.id=target_account AND g.branch_id=target_branch;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Account unavailable' USING ERRCODE='P0002';
    END IF;

    IF after_payment IS NOT NULL THEN
        SELECT c.recorded_at INTO cursor_time FROM finance.offline_collection c
        JOIN finance.payment p ON p.tenant_id=c.tenant_id AND p.id=c.payment_id
        WHERE c.tenant_id=tenant AND c.branch_id=target_branch AND p.account_id=target_account
          AND p.id=after_payment;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Cursor unavailable' USING ERRCODE='P0002';
        END IF;
    END IF;

    RETURN (
        WITH applied AS (
            SELECT a.demand_id,sum(a.amount) AS paid FROM finance.allocation a
            WHERE a.tenant_id=tenant AND a.account_id=target_account GROUP BY a.demand_id
        ), dues AS (
            SELECT d.id,d.amount,d.due_on,coalesce(a.paid,0) AS paid,
                coalesce((SELECT sum(x.amount) FROM finance.fee_relief x
                  WHERE x.tenant_id=tenant AND x.demand_id=d.id AND x.state='APPROVED'),0) AS reduction
            FROM finance.demand d LEFT JOIN applied a ON a.demand_id=d.id
            WHERE d.tenant_id=tenant AND d.account_id=target_account
        ), history AS (
            SELECT p.id,c.recorded_at,jsonb_build_object(
                'paymentId',p.id,'recordedAt',c.recorded_at,'amount',p.amount::text,
                'currency',p.currency,'status',p.status,'receiptNumber',r.receipt_no,
                'receiptId',r.id,'journalId',c.journal_id) AS item
            FROM finance.payment p
            JOIN finance.offline_collection c ON c.tenant_id=p.tenant_id AND c.payment_id=p.id
            LEFT JOIN finance.receipt r ON r.tenant_id=p.tenant_id AND r.payment_id=p.id
            WHERE p.tenant_id=tenant AND p.account_id=target_account AND c.branch_id=target_branch
              AND (after_payment IS NULL OR (c.recorded_at,p.id)<(cursor_time,after_payment))
            ORDER BY c.recorded_at DESC,p.id DESC LIMIT 26
        )
        SELECT jsonb_build_object(
            'feeAccountId',target_account,'currency',account_currency,
            'outstanding',coalesce(sum(amount-paid-reduction),0)::text,
            'reliefTotal',coalesce(sum(reduction),0)::text,
            'adjustments',coalesce((SELECT jsonb_agg(jsonb_build_object(
                'requestId',x.id,'demandId',x.demand_id,'category',x.category,'basis',x.basis,
                'value',x.request_value::text,'amount',x.amount::text,'status',x.state,
                'reason',x.reason,'requestedAt',x.requested_at,'decidedAt',x.decided_at,
                'canReview',x.state='PENDING' AND x.requested_by<>reviewer AND EXISTS (
                    SELECT 1 FROM iam.membership_role mr JOIN iam.role_permission rp
                      ON rp.tenant_id=mr.tenant_id AND rp.role_id=mr.role_id
                    WHERE mr.tenant_id=tenant AND mr.membership_id=reviewer AND rp.permission_code='finance.relief.decide'
                )) ORDER BY x.requested_at DESC,x.id)
                FROM finance.fee_relief x WHERE x.tenant_id=tenant AND x.account_id=target_account
                  AND x.branch_id=target_branch),'[]'::jsonb),
            'allocated',coalesce(sum(paid),0)::text,
            'demands',coalesce(jsonb_agg(jsonb_build_object('demandId',id,'dueOn',due_on,'reliefTotal',reduction::text,
                'amount',amount::text,'outstanding',(amount-paid-reduction)::text) ORDER BY due_on,id),'[]'::jsonb),
            'payments',coalesce((SELECT jsonb_agg(item ORDER BY recorded_at DESC,id DESC)
                FROM (SELECT * FROM history ORDER BY recorded_at DESC,id DESC LIMIT 25) page),'[]'::jsonb),
            'nextPaymentId',CASE WHEN (SELECT count(*) FROM history)>25 THEN
                (SELECT id FROM history ORDER BY recorded_at DESC,id DESC OFFSET 24 LIMIT 1) END)
        FROM dues
    );
END;
$$;

