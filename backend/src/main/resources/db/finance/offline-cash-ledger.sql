-- Set etutor.offline_cash_ledger to one approved branch/currency mapping in JSON.
-- Run as the finance deployment administrator after V056.
DO $$
DECLARE
    mapping jsonb := nullif(pg_catalog.current_setting('etutor.offline_cash_ledger',true),'')::jsonb;
    tenant uuid;
    branch uuid;
    currency_code text := mapping->>'currency';
    cash_account uuid;
    unapplied_account uuid;
    allocation jsonb;
    fee_head uuid;
    destination_kind text;
    destination_account uuid;
BEGIN
    PERFORM pg_catalog.set_config('search_path','pg_catalog',true);
    IF jsonb_typeof(mapping) IS DISTINCT FROM 'object'
       OR mapping->>'tenantSlug' IS NULL OR mapping->>'branchCode' IS NULL
       OR currency_code IS NULL OR currency_code !~ '^[A-Z]{3}$'
       OR jsonb_typeof(mapping->'allocations') IS DISTINCT FROM 'array'
       OR mapping - ARRAY['tenantSlug','branchCode','currency','cashAccountCode','unappliedAccountCode','allocations'] <> '{}'::jsonb THEN
        RAISE EXCEPTION 'Expected an offline cash mapping for one tenant, branch and currency' USING ERRCODE='22023';
    END IF;

    SELECT t.id INTO tenant FROM platform.tenant t
    WHERE t.slug=mapping->>'tenantSlug' AND t.status='ACTIVE' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active tenant unavailable for ledger mapping' USING ERRCODE='22023';
    END IF;
    PERFORM pg_catalog.set_config('app.tenant_id',tenant::text,true);

    SELECT b.id INTO branch FROM institution.branch b
    WHERE b.tenant_id=tenant AND b.code=mapping->>'branchCode' AND b.status='ACTIVE' FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active branch unavailable for ledger mapping' USING ERRCODE='22023';
    END IF;

    SELECT a.id INTO cash_account FROM finance.ledger_account a
    WHERE a.tenant_id=tenant AND a.code=mapping->>'cashAccountCode'
      AND a.currency=currency_code AND a.kind='ASSET' FOR SHARE;
    SELECT a.id INTO unapplied_account FROM finance.ledger_account a
    WHERE a.tenant_id=tenant AND a.code=mapping->>'unappliedAccountCode'
      AND a.currency=currency_code AND a.kind='LIABILITY' FOR SHARE;
    IF cash_account IS NULL OR unapplied_account IS NULL THEN
        RAISE EXCEPTION 'Cash asset and unapplied liability must exist in the selected tenant and currency' USING ERRCODE='22023';
    END IF;
    IF EXISTS (
        SELECT 1 FROM jsonb_array_elements(mapping->'allocations') a
        GROUP BY a->>'feeHeadCode' HAVING count(*)>1
    ) THEN
        RAISE EXCEPTION 'Fee head mapping appears more than once' USING ERRCODE='22023';
    END IF;

    INSERT INTO finance.offline_cash_posting_config(tenant_id,branch_id,currency,cash_account_id,unapplied_account_id)
    VALUES (tenant,branch,currency_code,cash_account,unapplied_account) ON CONFLICT DO NOTHING;
    IF NOT EXISTS (
        SELECT 1 FROM finance.offline_cash_posting_config c
        WHERE c.tenant_id=tenant AND c.branch_id=branch AND c.currency=currency_code
          AND c.cash_account_id=cash_account AND c.unapplied_account_id=unapplied_account
    ) THEN
        RAISE EXCEPTION 'Existing cash posting mapping differs from the proposed mapping' USING ERRCODE='23505';
    END IF;

    FOR allocation IN SELECT value FROM jsonb_array_elements(mapping->'allocations') LOOP
        IF jsonb_typeof(allocation) <> 'object' OR allocation - ARRAY['feeHeadCode','ledgerAccountCode'] <> '{}'::jsonb THEN
            RAISE EXCEPTION 'Expected a fee head and destination ledger account' USING ERRCODE='22023';
        END IF;
        SELECT h.id, CASE WHEN h.kind='DEPOSIT' THEN 'LIABILITY' ELSE 'REVENUE' END
        INTO fee_head,destination_kind FROM finance.fee_head h
        WHERE h.tenant_id=tenant AND h.code=allocation->>'feeHeadCode' FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Fee head unavailable for ledger mapping' USING ERRCODE='22023';
        END IF;
        SELECT a.id INTO destination_account FROM finance.ledger_account a
        WHERE a.tenant_id=tenant AND a.code=allocation->>'ledgerAccountCode'
          AND a.currency=currency_code AND a.kind=destination_kind AND a.id<>unapplied_account FOR SHARE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Destination account must match the fee head type and currency and differ from unapplied cash'
                USING ERRCODE='22023';
        END IF;

        INSERT INTO finance.offline_cash_allocation_config(tenant_id,branch_id,fee_head_id,currency,ledger_account_id)
        VALUES (tenant,branch,fee_head,currency_code,destination_account) ON CONFLICT DO NOTHING;
        IF NOT EXISTS (
            SELECT 1 FROM finance.offline_cash_allocation_config c
            WHERE c.tenant_id=tenant AND c.branch_id=branch AND c.currency=currency_code
              AND c.fee_head_id=fee_head AND c.ledger_account_id=destination_account
        ) THEN
            RAISE EXCEPTION 'Existing fee head mapping differs from the proposed mapping' USING ERRCODE='23505';
        END IF;
    END LOOP;
END;
$$ LANGUAGE plpgsql;
