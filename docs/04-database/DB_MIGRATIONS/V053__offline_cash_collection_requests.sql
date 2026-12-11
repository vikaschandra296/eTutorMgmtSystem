CREATE TABLE finance.offline_collection (
    tenant_id uuid NOT NULL,
    payment_id uuid NOT NULL,
    branch_id uuid NOT NULL,
    recorded_by uuid NOT NULL,
    cash_reference text NOT NULL CHECK (cash_reference ~ '^[A-Za-z0-9][A-Za-z0-9._/-]{0,63}$'),
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (tenant_id,payment_id),
    UNIQUE (tenant_id,branch_id,cash_reference),
    FOREIGN KEY (tenant_id,payment_id) REFERENCES finance.payment(tenant_id,id),
    FOREIGN KEY (tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id),
    FOREIGN KEY (tenant_id,recorded_by) REFERENCES iam.membership(tenant_id,id)
);
ALTER TABLE finance.offline_collection ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.offline_collection FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON finance.offline_collection
    USING (tenant_id = nullif(current_setting('app.tenant_id',true),'')::uuid)
    WITH CHECK (tenant_id = nullif(current_setting('app.tenant_id',true),'')::uuid);

CREATE ROLE etutor_offline_collection_owner NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA finance TO etutor_offline_collection_owner;
GRANT USAGE ON SCHEMA iam,student,academic TO etutor_offline_collection_owner;
GRANT SELECT (tenant_id,id,enrollment_id,currency) ON finance.fee_account TO etutor_offline_collection_owner;
GRANT SELECT (tenant_id,id,group_id) ON student.enrollment TO etutor_offline_collection_owner;
GRANT SELECT (tenant_id,id,branch_id) ON academic.learning_group TO etutor_offline_collection_owner;
GRANT SELECT (tenant_id,branch_id,membership_id) ON iam.branch_grant TO etutor_offline_collection_owner;
GRANT INSERT (tenant_id,id,account_id,currency,amount,idempotency_key,provider,provider_account,provider_reference,status)
    ON finance.payment TO etutor_offline_collection_owner;
GRANT INSERT (tenant_id,payment_id,branch_id,recorded_by,cash_reference)
    ON finance.offline_collection TO etutor_offline_collection_owner;

CREATE FUNCTION finance.record_offline_cash(
    target_account uuid, target_branch uuid, actor_membership uuid, reference text, recorded_amount numeric
) RETURNS TABLE(payment_id uuid, currency text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    tenant uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    payment_currency char(3);
    payment uuid := gen_random_uuid();
BEGIN
    IF recorded_amount IS NULL OR recorded_amount <= 0 OR recorded_amount >= 1000000000000000
        OR scale(recorded_amount) > 4 OR reference IS NULL OR reference !~ '^[A-Za-z0-9][A-Za-z0-9._/-]{0,63}$' THEN
        RAISE EXCEPTION 'Invalid offline cash request' USING ERRCODE='22023';
    END IF;

    SELECT f.currency INTO payment_currency
    FROM finance.fee_account f
    JOIN student.enrollment e ON e.tenant_id=f.tenant_id AND e.id=f.enrollment_id
    JOIN academic.learning_group g ON g.tenant_id=e.tenant_id AND g.id=e.group_id
    JOIN iam.branch_grant b ON b.tenant_id=g.tenant_id AND b.branch_id=g.branch_id
    WHERE f.tenant_id=tenant AND f.id=target_account AND g.branch_id=target_branch AND b.membership_id=actor_membership;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Fee account unavailable' USING ERRCODE='P0002';
    END IF;

    INSERT INTO finance.payment(tenant_id,id,account_id,currency,amount,idempotency_key,
                                provider,provider_account,provider_reference,status)
    VALUES (tenant,payment,target_account,payment_currency,recorded_amount,'offline-cash/'||payment::text,
            'OFFLINE_CASH',target_branch::text,reference,'PENDING');
    INSERT INTO finance.offline_collection(tenant_id,payment_id,branch_id,recorded_by,cash_reference)
    VALUES (tenant,payment,target_branch,actor_membership,reference);
    RETURN QUERY SELECT payment,payment_currency::text;
END;
$$;

ALTER FUNCTION finance.record_offline_cash(uuid,uuid,uuid,text,numeric) OWNER TO etutor_offline_collection_owner;
REVOKE CREATE ON SCHEMA finance FROM etutor_offline_collection_owner;
REVOKE ALL ON FUNCTION finance.record_offline_cash(uuid,uuid,uuid,text,numeric) FROM PUBLIC;
