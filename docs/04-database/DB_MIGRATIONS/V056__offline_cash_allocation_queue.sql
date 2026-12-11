CREATE INDEX offline_cash_allocation_pending_order
    ON finance.offline_cash_allocation_request (tenant_id,requested_at,id)
    WHERE journal_id IS NULL;

CREATE ROLE etutor_cash_allocation_reader NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA finance TO etutor_cash_allocation_reader;
GRANT USAGE ON SCHEMA iam, platform TO etutor_cash_allocation_reader;
GRANT EXECUTE ON FUNCTION platform.active_runtime_tenant() TO etutor_cash_allocation_reader;
GRANT SELECT (tenant_id,id,issuer,subject,status) ON iam.membership TO etutor_cash_allocation_reader;
GRANT SELECT (tenant_id,role_id,membership_id) ON iam.membership_role TO etutor_cash_allocation_reader;
GRANT SELECT (tenant_id,role_id,permission_code) ON iam.role_permission TO etutor_cash_allocation_reader;
GRANT SELECT (tenant_id,branch_id,membership_id) ON iam.branch_grant TO etutor_cash_allocation_reader;
GRANT SELECT (tenant_id,payment_id,branch_id) ON finance.offline_collection TO etutor_cash_allocation_reader;
GRANT SELECT (tenant_id,id,currency,status) ON finance.payment TO etutor_cash_allocation_reader;
GRANT SELECT (tenant_id,payment_id,demand_id) ON finance.allocation TO etutor_cash_allocation_reader;
GRANT SELECT (tenant_id,id,payment_id,demand_id,amount,effective_on,requested_by,requested_at,journal_id)
    ON finance.offline_cash_allocation_request TO etutor_cash_allocation_reader;

CREATE FUNCTION finance.pending_offline_cash_allocations(
    actor_issuer text, actor_subject text, target_branch uuid,
    after_requested_at timestamptz, after_request_id uuid, page_size integer
) RETURNS TABLE(request_id uuid, payment_id uuid, demand_id uuid, amount numeric, currency text,
                effective_on date, requested_at timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    tenant uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    reviewer uuid;
BEGIN
    IF target_branch IS NULL OR page_size IS NULL OR page_size NOT BETWEEN 1 AND 101
       OR (after_requested_at IS NULL) <> (after_request_id IS NULL) THEN
        RAISE EXCEPTION 'Invalid allocation queue parameters' USING ERRCODE='22023';
    END IF;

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

    RETURN QUERY
    SELECT r.id,r.payment_id,r.demand_id,r.amount,p.currency::text,r.effective_on,r.requested_at
    FROM finance.offline_cash_allocation_request r
    JOIN finance.offline_collection c ON c.tenant_id=r.tenant_id AND c.payment_id=r.payment_id
    JOIN finance.payment p ON p.tenant_id=r.tenant_id AND p.id=r.payment_id
    WHERE r.tenant_id=tenant AND c.branch_id=target_branch AND r.journal_id IS NULL
      AND p.status='SETTLED' AND r.requested_by<>reviewer
      AND (after_requested_at IS NULL OR (r.requested_at,r.id)>(after_requested_at,after_request_id))
      AND NOT EXISTS (
          SELECT 1 FROM finance.allocation a
          WHERE a.tenant_id=r.tenant_id AND a.payment_id=r.payment_id AND a.demand_id=r.demand_id
      )
    ORDER BY r.requested_at,r.id
    LIMIT page_size;
END;
$$;

ALTER FUNCTION finance.pending_offline_cash_allocations(text,text,uuid,timestamptz,uuid,integer)
    OWNER TO etutor_cash_allocation_reader;
REVOKE CREATE ON SCHEMA finance FROM etutor_cash_allocation_reader;
REVOKE ALL ON FUNCTION finance.pending_offline_cash_allocations(text,text,uuid,timestamptz,uuid,integer) FROM PUBLIC;
