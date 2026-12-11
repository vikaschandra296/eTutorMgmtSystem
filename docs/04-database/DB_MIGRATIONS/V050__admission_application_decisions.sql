CREATE ROLE etutor_admission_decision NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA admission TO etutor_admission_decision;
GRANT USAGE ON SCHEMA iam, integration TO etutor_admission_decision;
GRANT SELECT (tenant_id, id, branch_id, group_id, status, version),
    UPDATE (status, version) ON admission.application TO etutor_admission_decision;
GRANT SELECT (tenant_id, membership_id, branch_id) ON iam.branch_grant TO etutor_admission_decision;
GRANT INSERT (tenant_id,event_id,aggregate_id,aggregate_version,event_type,schema_version,payload)
    ON integration.outbox TO etutor_admission_decision;

CREATE FUNCTION admission.transition_application(
    application_id uuid, target_branch uuid, actor_membership uuid, expected_version bigint, next_status text
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    tenant uuid := nullif(current_setting('app.tenant_id', true), '')::uuid;
    required_status text;
    current_status text;
    current_version bigint;
    group_id uuid;
BEGIN
    required_status := CASE next_status
        WHEN 'SUBMITTED' THEN 'DRAFT'
        WHEN 'REVIEW' THEN 'SUBMITTED'
        WHEN 'APPROVED' THEN 'REVIEW'
        ELSE NULL END;
    IF required_status IS NULL OR expected_version IS NULL OR expected_version < 0
        OR expected_version = 9223372036854775807 THEN
        RAISE EXCEPTION 'Invalid application transition' USING ERRCODE = '22023';
    END IF;

    SELECT a.status, a.version, a.group_id INTO current_status, current_version, group_id
    FROM admission.application a
    WHERE a.tenant_id = tenant AND a.id = application_id AND a.branch_id = target_branch
      AND EXISTS (
          SELECT 1 FROM iam.branch_grant b
          WHERE b.tenant_id = a.tenant_id AND b.branch_id = a.branch_id AND b.membership_id = actor_membership
      )
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Admission application unavailable' USING ERRCODE = 'P0002';
    END IF;
    IF current_status <> required_status OR current_version <> expected_version THEN
        RAISE EXCEPTION 'Admission status or version has changed' USING ERRCODE = '23514';
    END IF;

    UPDATE admission.application a SET status = next_status, version = a.version + 1
    WHERE a.tenant_id = tenant AND a.id = application_id
    RETURNING a.version INTO current_version;
    IF next_status = 'APPROVED' THEN
        INSERT INTO integration.outbox(
            tenant_id,event_id,aggregate_id,aggregate_version,event_type,schema_version,payload
        ) VALUES (
            tenant,gen_random_uuid(),application_id,current_version,'AdmissionApproved',1,
            jsonb_build_object('applicationId',application_id,'branchId',target_branch,'groupId',group_id)
        );
    END IF;
    RETURN current_version;
END;
$$;

ALTER FUNCTION admission.transition_application(uuid,uuid,uuid,bigint,text) OWNER TO etutor_admission_decision;
REVOKE CREATE ON SCHEMA admission FROM etutor_admission_decision;
REVOKE ALL ON FUNCTION admission.transition_application(uuid,uuid,uuid,bigint,text) FROM PUBLIC;
