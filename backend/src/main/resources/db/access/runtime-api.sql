-- Apply after the canonical migrations with a deployment administrator connection.
-- Set etutor.runtime_role to the existing, dedicated API login.
-- Set etutor.invitation_relay to true only on instances that deliver invitations.
DO $$
DECLARE
    login_name text := nullif(pg_catalog.current_setting('etutor.runtime_role', true), '');
    enable_relay boolean := coalesce(nullif(pg_catalog.current_setting('etutor.invitation_relay', true), '')::boolean, false);
    login_oid oid;
BEGIN
    PERFORM pg_catalog.set_config('search_path', 'pg_catalog', true);
    SELECT r.oid INTO login_oid
    FROM pg_catalog.pg_roles r
    WHERE r.rolname=login_name AND r.rolcanlogin AND r.rolname<>current_user
      AND NOT (r.rolsuper OR r.rolbypassrls OR r.rolcreatedb OR r.rolcreaterole OR r.rolreplication)
      AND NOT EXISTS (SELECT 1 FROM pg_catalog.pg_auth_members m WHERE m.member=r.oid)
      AND NOT pg_catalog.has_database_privilege(r.oid, current_database(), 'CREATE')
      AND NOT EXISTS (
          SELECT 1 FROM pg_catalog.pg_namespace n
          WHERE n.nspname NOT LIKE 'pg\_%' AND n.nspname<>'information_schema'
            AND pg_catalog.has_schema_privilege(r.oid,n.oid,'CREATE')
      )
      AND NOT EXISTS (
          SELECT 1 FROM pg_catalog.pg_class c
          JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
          WHERE n.nspname NOT LIKE 'pg\_%' AND n.nspname<>'information_schema'
            AND c.relkind IN ('r','p') AND c.relowner=r.oid
      );
    IF NOT FOUND THEN
        RAISE EXCEPTION 'etutor.runtime_role must name an existing dedicated restricted login' USING ERRCODE='22023';
    END IF;

    EXECUTE format('GRANT CONNECT ON DATABASE %I TO %I', current_database(), login_name);
    EXECUTE format('GRANT USAGE ON SCHEMA institution, iam, academic, integration, platform, admission, finance, student TO %I', login_name);

    EXECUTE format('GRANT SELECT (tenant_id,id,code,name,status,version),
        INSERT (tenant_id,id,code,name,status,version) ON institution.branch TO %I', login_name);
    EXECUTE format('GRANT SELECT (tenant_id,id,issuer,subject,status) ON iam.membership TO %I', login_name);
    EXECUTE format('GRANT SELECT (tenant_id,role_id,membership_id) ON iam.membership_role TO %I', login_name);
    EXECUTE format('GRANT SELECT (tenant_id,role_id,permission_code) ON iam.role_permission TO %I', login_name);
    EXECUTE format('GRANT SELECT (tenant_id,membership_id,branch_id), INSERT (tenant_id,membership_id,branch_id)
        ON iam.branch_grant TO %I', login_name);
    EXECUTE format('GRANT INSERT (tenant_id,id,invited_by,email) ON iam.admin_invitation TO %I', login_name);

    EXECUTE format('GRANT SELECT (tenant_id,id), INSERT (tenant_id,id,code,starts_on,ends_on,status)
        ON academic.academic_year TO %I', login_name);
    EXECUTE format('GRANT SELECT (tenant_id,id), INSERT (tenant_id,id,code,name,kind)
        ON academic.program TO %I', login_name);
    EXECUTE format('GRANT SELECT (tenant_id,id,branch_id,capacity), UPDATE (capacity),
        INSERT (tenant_id,id,branch_id,year_id,program_id,code,capacity) ON academic.learning_group TO %I', login_name);
    EXECUTE format('GRANT SELECT (tenant_id,group_id,revision) ON academic.capacity_guard TO %I', login_name);
    EXECUTE format('GRANT INSERT (tenant_id,id,branch_id,group_id,application_no,applicant_name,status)
        ON admission.application TO %I', login_name);

    EXECUTE format('GRANT SELECT (tenant_id,actor_id,operation,idempotency_key,request_hash,status,response_body),
        INSERT (tenant_id,actor_id,operation,idempotency_key,request_hash),
        UPDATE (status,response_status,completed_at,resource_id,response_body)
        ON integration.idempotency_request TO %I', login_name);

    EXECUTE format('GRANT EXECUTE ON FUNCTION platform.active_runtime_tenant(),
        iam.set_staff_branch_access(uuid,uuid,uuid,boolean),
        platform.request_tenant_provisioning(text,text,text,bytea,text,text),
        platform.activate_tenant(text,text,uuid), platform.bootstrap_first_administrator(text,text,uuid,text),
        iam.accept_admin_invitation(uuid,text,text,text), iam.reissue_expired_admin_invitation(uuid),
        admission.transition_application(uuid,uuid,uuid,bigint,text),
        admission.reserve_application_seat(uuid,uuid,uuid,bigint),
        admission.enroll_approved_application(uuid,uuid,uuid,bigint,text,date),
        finance.initialize_enrollment_fees(uuid,uuid,uuid,bigint,uuid),
        finance.record_offline_cash(uuid,uuid,uuid,text,numeric),
        finance.approve_offline_cash(uuid,uuid,uuid,date),
        finance.request_offline_cash_allocation(uuid,uuid,uuid,uuid,numeric,date),
        finance.approve_offline_cash_allocation(uuid,uuid,uuid),
        student.attendance_register(text,text,uuid,uuid,date),
        student.mark_attendance(uuid,uuid,uuid,date,jsonb),
        student.find_profiles(text,text,uuid,text,uuid,uuid),
        student.save_profile(uuid,uuid,uuid,bigint,text,text,text),
        finance.request_fee_relief(uuid,uuid,uuid,uuid,text,text,numeric,text),
        finance.decide_fee_relief(uuid,uuid,uuid,uuid,text),
        academic.teacher_workspace(text,text,uuid),
        academic.teaching_command(uuid,uuid,text,text,uuid,jsonb),
        academic.homework_board(text,text,uuid,date,uuid),
        academic.change_homework(uuid,uuid,jsonb),
        academic.calendar_month(text,text,uuid,date),
        academic.save_calendar_entry(uuid,uuid,uuid,bigint,uuid,text,text,date,date,text,boolean),
        academic.exam_register(text,text,uuid),
        academic.change_exam(uuid,uuid,jsonb),
        academic.teaching_plan(text,text,uuid),
        academic.change_teaching_plan(uuid,uuid,jsonb),
        integration.staff_inbox(text,text,uuid,text,text,text,integer),
        finance.fee_statement(text,text,uuid,uuid,uuid),
        finance.pending_offline_cash_allocations(text,text,uuid,timestamptz,uuid,integer) TO %I', login_name);

    IF enable_relay THEN
        EXECUTE format('GRANT EXECUTE ON FUNCTION integration.claim_invitation_email(),
            integration.invitation_email_recipient(uuid,uuid,uuid),
            integration.finish_invitation_email(uuid,uuid,uuid,text) TO %I', login_name);
    END IF;
END;
$$ LANGUAGE plpgsql;
