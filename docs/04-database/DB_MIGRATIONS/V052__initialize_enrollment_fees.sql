CREATE ROLE etutor_enrollment_fee_owner NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA finance TO etutor_enrollment_fee_owner;
GRANT USAGE ON SCHEMA admission, student, iam, integration TO etutor_enrollment_fee_owner;
GRANT SELECT (tenant_id,id,branch_id,group_id,status,version),
    UPDATE (status,version) ON admission.application TO etutor_enrollment_fee_owner;
GRANT SELECT (tenant_id,membership_id,branch_id) ON iam.branch_grant TO etutor_enrollment_fee_owner;
GRANT SELECT (tenant_id,id,application_id,group_id,status) ON student.enrollment TO etutor_enrollment_fee_owner;
GRANT SELECT (tenant_id,id,group_id,currency,status) ON finance.fee_structure TO etutor_enrollment_fee_owner;
GRANT SELECT (tenant_id,id,structure_id,due_on,amount) ON finance.installment TO etutor_enrollment_fee_owner;
GRANT INSERT (tenant_id,id,enrollment_id,currency) ON finance.fee_account TO etutor_enrollment_fee_owner;
GRANT INSERT (tenant_id,id,account_id,installment_id,amount,due_on) ON finance.demand TO etutor_enrollment_fee_owner;
GRANT INSERT (tenant_id,event_id,aggregate_id,aggregate_version,event_type,schema_version,payload)
    ON integration.outbox TO etutor_enrollment_fee_owner;

CREATE FUNCTION finance.initialize_enrollment_fees(
    target_application uuid, target_branch uuid, actor_membership uuid, expected_version bigint, target_structure uuid
) RETURNS TABLE(enrollment_id uuid, fee_account_id uuid, demand_count integer, application_version bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    tenant uuid := nullif(current_setting('app.tenant_id', true), '')::uuid;
    current_state text;
    current_version bigint;
    target_group uuid;
    target_enrollment uuid;
    new_account uuid := gen_random_uuid();
    fee_currency char(3);
    rows_created integer;
BEGIN
    SELECT a.status,a.version,a.group_id INTO current_state,current_version,target_group
    FROM admission.application a
    WHERE a.tenant_id=tenant AND a.id=target_application AND a.branch_id=target_branch
      AND EXISTS (
          SELECT 1 FROM iam.branch_grant b
          WHERE b.tenant_id=tenant AND b.membership_id=actor_membership AND b.branch_id=target_branch
      )
    FOR NO KEY UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Admission application unavailable' USING ERRCODE = 'P0002';
    END IF;
    IF current_state <> 'ENROLLING' OR current_version IS DISTINCT FROM expected_version
        OR current_version = 9223372036854775807 THEN
        RAISE EXCEPTION 'Application must be enrolling at the expected version' USING ERRCODE = '23514';
    END IF;

    SELECT e.id INTO target_enrollment FROM student.enrollment e
    WHERE e.tenant_id=tenant AND e.application_id=target_application
      AND e.group_id=target_group AND e.status='ACTIVE';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'An active linked enrollment is required' USING ERRCODE = '23514';
    END IF;
    SELECT f.currency INTO fee_currency FROM finance.fee_structure f
    WHERE f.tenant_id=tenant AND f.id=target_structure AND f.group_id=target_group AND f.status='PUBLISHED';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Published fee structure unavailable for this group' USING ERRCODE = 'P0002';
    END IF;

    INSERT INTO finance.fee_account(tenant_id,id,enrollment_id,currency)
    VALUES (tenant,new_account,target_enrollment,fee_currency);
    INSERT INTO finance.demand(tenant_id,id,account_id,installment_id,amount,due_on)
    SELECT tenant,gen_random_uuid(),new_account,i.id,i.amount,i.due_on
    FROM finance.installment i WHERE i.tenant_id=tenant AND i.structure_id=target_structure;
    GET DIAGNOSTICS rows_created = ROW_COUNT;
    IF rows_created = 0 THEN
        RAISE EXCEPTION 'Published fee structure has no installments' USING ERRCODE = '23514';
    END IF;

    UPDATE admission.application a SET status='ENROLLED',version=a.version+1
    WHERE a.tenant_id=tenant AND a.id=target_application RETURNING a.version INTO current_version;
    INSERT INTO integration.outbox(tenant_id,event_id,aggregate_id,aggregate_version,event_type,schema_version,payload)
    VALUES (tenant,gen_random_uuid(),target_application,current_version,'StudentEnrolled',1,
        jsonb_build_object('applicationId',target_application,'branchId',target_branch,'groupId',target_group,
                           'enrollmentId',target_enrollment,'feeAccountId',new_account));
    RETURN QUERY SELECT target_enrollment,new_account,rows_created,current_version;
END;
$$;

ALTER FUNCTION finance.initialize_enrollment_fees(uuid,uuid,uuid,bigint,uuid) OWNER TO etutor_enrollment_fee_owner;
REVOKE CREATE ON SCHEMA finance FROM etutor_enrollment_fee_owner;
REVOKE ALL ON FUNCTION finance.initialize_enrollment_fees(uuid,uuid,uuid,bigint,uuid) FROM PUBLIC;
