CREATE ROLE etutor_statement_reader NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA finance TO etutor_statement_reader;
GRANT USAGE ON SCHEMA iam, platform TO etutor_statement_reader;
GRANT EXECUTE ON FUNCTION platform.active_runtime_tenant() TO etutor_statement_reader;
GRANT SELECT (tenant_id,id,issuer,subject,status) ON iam.membership TO etutor_statement_reader;
GRANT SELECT (tenant_id,role_id,membership_id) ON iam.membership_role TO etutor_statement_reader;
GRANT SELECT (tenant_id,role_id,permission_code) ON iam.role_permission TO etutor_statement_reader;
GRANT SELECT (tenant_id,branch_id,membership_id) ON iam.branch_grant TO etutor_statement_reader;
GRANT USAGE ON SCHEMA student, academic TO etutor_statement_reader;
GRANT SELECT (tenant_id,id,enrollment_id,currency) ON finance.fee_account TO etutor_statement_reader;
GRANT SELECT (tenant_id,id,group_id) ON student.enrollment TO etutor_statement_reader;
GRANT SELECT (tenant_id,id,branch_id) ON academic.learning_group TO etutor_statement_reader;
GRANT SELECT (tenant_id,id,account_id,amount,due_on) ON finance.demand TO etutor_statement_reader;
GRANT SELECT (tenant_id,account_id,demand_id,amount) ON finance.allocation TO etutor_statement_reader;
GRANT SELECT (tenant_id,id,account_id,amount,currency,status) ON finance.payment TO etutor_statement_reader;
GRANT SELECT (tenant_id,payment_id,branch_id,recorded_at,journal_id) ON finance.offline_collection TO etutor_statement_reader;
GRANT SELECT (tenant_id,id,payment_id,receipt_no) ON finance.receipt TO etutor_statement_reader;

CREATE FUNCTION finance.fee_statement(actor_issuer text, actor_subject text, target_branch uuid,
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
            SELECT d.id,d.amount,d.due_on,coalesce(a.paid,0) AS paid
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
            'outstanding',coalesce(sum(amount-paid),0)::text,
            'allocated',coalesce(sum(paid),0)::text,
            'demands',coalesce(jsonb_agg(jsonb_build_object('demandId',id,'dueOn',due_on,
                'amount',amount::text,'outstanding',(amount-paid)::text) ORDER BY due_on,id),'[]'::jsonb),
            'payments',coalesce((SELECT jsonb_agg(item ORDER BY recorded_at DESC,id DESC)
                FROM (SELECT * FROM history ORDER BY recorded_at DESC,id DESC LIMIT 25) page),'[]'::jsonb),
            'nextPaymentId',CASE WHEN (SELECT count(*) FROM history)>25 THEN
                (SELECT id FROM history ORDER BY recorded_at DESC,id DESC OFFSET 24 LIMIT 1) END)
        FROM dues
    );
END;
$$;

ALTER FUNCTION finance.fee_statement(text,text,uuid,uuid,uuid) OWNER TO etutor_statement_reader;
REVOKE CREATE ON SCHEMA finance FROM etutor_statement_reader;
REVOKE ALL ON FUNCTION finance.fee_statement(text,text,uuid,uuid,uuid) FROM PUBLIC;
