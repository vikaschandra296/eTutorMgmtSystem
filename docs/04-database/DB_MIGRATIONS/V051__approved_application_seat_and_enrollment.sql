CREATE ROLE etutor_admission_enrollment NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA admission TO etutor_admission_enrollment;
GRANT USAGE ON SCHEMA academic, iam, student, integration TO etutor_admission_enrollment;
GRANT SELECT (tenant_id,id,branch_id,group_id,status,version,applicant_name,birth_date),
    UPDATE (status,version) ON admission.application TO etutor_admission_enrollment;
GRANT SELECT (tenant_id,id,branch_id), UPDATE (capacity)
    ON academic.learning_group TO etutor_admission_enrollment;
GRANT SELECT (tenant_id,membership_id,branch_id) ON iam.branch_grant TO etutor_admission_enrollment;
GRANT SELECT ON admission.seat_reservation TO etutor_admission_enrollment;
GRANT INSERT (tenant_id,application_id,group_id,status,expires_at), UPDATE (status,expires_at)
    ON admission.seat_reservation TO etutor_admission_enrollment;
GRANT INSERT (tenant_id,id,student_no,legal_name,birth_date) ON student.person TO etutor_admission_enrollment;
GRANT INSERT (tenant_id,id,student_id,group_id,application_id,starts_on,status),
    SELECT (tenant_id,application_id,group_id,status) ON student.enrollment TO etutor_admission_enrollment;
GRANT INSERT (tenant_id,event_id,aggregate_id,aggregate_version,event_type,schema_version,payload)
    ON integration.outbox TO etutor_admission_enrollment;

-- Both commands take the learning group lock before the application lock.
-- The V042 guard also serializes occupancy changes from other entry points.
CREATE FUNCTION admission.lock_approved_application(
    target_tenant uuid, target_application uuid, target_branch uuid, actor_membership uuid, expected_version bigint
) RETURNS uuid
LANGUAGE plpgsql SET search_path = pg_catalog AS $$
DECLARE
    target_group uuid;
    application_status text;
    application_version bigint;
BEGIN
    SELECT a.group_id INTO target_group
    FROM admission.application a JOIN iam.branch_grant b
      ON b.tenant_id = a.tenant_id AND b.branch_id = a.branch_id AND b.membership_id = actor_membership
    WHERE a.tenant_id = target_tenant AND a.id = target_application AND a.branch_id = target_branch;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Admission application unavailable' USING ERRCODE = 'P0002';
    END IF;

    PERFORM 1 FROM academic.learning_group g
    WHERE g.tenant_id = target_tenant AND g.id = target_group AND g.branch_id = target_branch
    FOR NO KEY UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Learning group unavailable' USING ERRCODE = 'P0002';
    END IF;

    SELECT a.status, a.version INTO application_status, application_version
    FROM admission.application a
    WHERE a.tenant_id = target_tenant AND a.id = target_application
      AND a.branch_id = target_branch AND a.group_id = target_group
    FOR NO KEY UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Admission application unavailable' USING ERRCODE = 'P0002';
    END IF;
    IF application_status <> 'APPROVED' OR application_version IS DISTINCT FROM expected_version THEN
        RAISE EXCEPTION 'Application must be approved at the expected version' USING ERRCODE = '23514';
    END IF;
    RETURN target_group;
END;
$$;

CREATE FUNCTION admission.reserve_application_seat(
    target_application uuid, target_branch uuid, actor_membership uuid, expected_version bigint
) RETURNS timestamptz
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    tenant uuid := nullif(current_setting('app.tenant_id', true), '')::uuid;
    target_group uuid;
    hold_status text;
    hold_expiry timestamptz;
BEGIN
    target_group := admission.lock_approved_application(tenant,target_application,target_branch,actor_membership,expected_version);
    SELECT r.status,r.expires_at INTO hold_status,hold_expiry
    FROM admission.seat_reservation r
    WHERE r.tenant_id=tenant AND r.application_id=target_application FOR UPDATE;
    IF FOUND THEN
        IF hold_status = 'COMMITTED' THEN
            RAISE EXCEPTION 'Seat reservation has been committed' USING ERRCODE = '23514';
        END IF;
        IF hold_status = 'HELD' AND hold_expiry > clock_timestamp() THEN
            RETURN hold_expiry;
        END IF;
        hold_expiry := clock_timestamp() + interval '30 minutes';
        UPDATE admission.seat_reservation
        SET status='HELD',expires_at=hold_expiry
        WHERE tenant_id=tenant AND application_id=target_application;
    ELSE
        hold_expiry := clock_timestamp() + interval '30 minutes';
        INSERT INTO admission.seat_reservation(tenant_id,application_id,group_id,status,expires_at)
        VALUES (tenant,target_application,target_group,'HELD',hold_expiry);
    END IF;
    RETURN hold_expiry;
END;
$$;

CREATE FUNCTION admission.enroll_approved_application(
    target_application uuid, target_branch uuid, actor_membership uuid, expected_version bigint,
    new_student_no text, enrollment_start date
) RETURNS TABLE(enrollment_id uuid, student_id uuid, application_version bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    tenant uuid := nullif(current_setting('app.tenant_id', true), '')::uuid;
    target_group uuid;
    new_student uuid := gen_random_uuid();
    new_enrollment uuid := gen_random_uuid();
    updated_version bigint;
BEGIN
    IF enrollment_start IS NULL OR new_student_no IS NULL OR length(btrim(new_student_no)) NOT BETWEEN 1 AND 64
        OR expected_version = 9223372036854775807 THEN
        RAISE EXCEPTION 'Invalid enrollment request' USING ERRCODE = '22023';
    END IF;
    target_group := admission.lock_approved_application(tenant,target_application,target_branch,actor_membership,expected_version);
    UPDATE admission.seat_reservation r SET status='COMMITTED'
    WHERE r.tenant_id=tenant AND r.application_id=target_application AND r.group_id=target_group
      AND r.status='HELD' AND r.expires_at > clock_timestamp();
    IF NOT FOUND THEN
        RAISE EXCEPTION 'An unexpired seat hold is required' USING ERRCODE = '23514';
    END IF;

    INSERT INTO student.person(tenant_id,id,student_no,legal_name,birth_date)
    SELECT tenant,new_student,new_student_no,a.applicant_name,a.birth_date
    FROM admission.application a WHERE a.tenant_id=tenant AND a.id=target_application;
    INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,application_id,starts_on,status)
    VALUES (tenant,new_enrollment,new_student,target_group,target_application,enrollment_start,'ACTIVE');

    UPDATE admission.application a SET status='ENROLLING',version=a.version+1
    WHERE a.tenant_id=tenant AND a.id=target_application RETURNING a.version INTO updated_version;

    INSERT INTO integration.outbox(tenant_id,event_id,aggregate_id,aggregate_version,event_type,schema_version,payload)
    VALUES (tenant,gen_random_uuid(),target_application,updated_version,'EnrollmentFeeInitializationRequested',1,
        jsonb_build_object('applicationId',target_application,'branchId',target_branch,
                           'groupId',target_group,'enrollmentId',new_enrollment));
    RETURN QUERY SELECT new_enrollment,new_student,updated_version;
END;
$$;

ALTER FUNCTION admission.lock_approved_application(uuid,uuid,uuid,uuid,bigint) OWNER TO etutor_admission_enrollment;
ALTER FUNCTION admission.reserve_application_seat(uuid,uuid,uuid,bigint) OWNER TO etutor_admission_enrollment;
ALTER FUNCTION admission.enroll_approved_application(uuid,uuid,uuid,bigint,text,date) OWNER TO etutor_admission_enrollment;
-- The deferred V042 check can execute at commit under a restricted runtime login.
-- Its owner only needs the scoped SELECT grant on enrollment.
ALTER FUNCTION admission.require_committed_enrollment_link() SECURITY DEFINER;
ALTER FUNCTION admission.require_committed_enrollment_link() OWNER TO etutor_admission_enrollment;
REVOKE ALL ON FUNCTION admission.require_committed_enrollment_link() FROM PUBLIC;
REVOKE CREATE ON SCHEMA admission FROM etutor_admission_enrollment;
REVOKE ALL ON FUNCTION admission.lock_approved_application(uuid,uuid,uuid,uuid,bigint),
    admission.reserve_application_seat(uuid,uuid,uuid,bigint),
    admission.enroll_approved_application(uuid,uuid,uuid,bigint,text,date) FROM PUBLIC;
