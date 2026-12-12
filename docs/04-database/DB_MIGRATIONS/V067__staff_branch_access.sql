CREATE ROLE etutor_staff_branch_access NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA iam TO etutor_staff_branch_access;
GRANT SELECT (tenant_id, id, status) ON iam.membership TO etutor_staff_branch_access;
GRANT SELECT (tenant_id, membership_id, role_id) ON iam.membership_role TO etutor_staff_branch_access;
GRANT SELECT (tenant_id, role_id, permission_code) ON iam.role_permission TO etutor_staff_branch_access;
GRANT SELECT (tenant_id, membership_id, branch_id),
    INSERT (tenant_id, membership_id, branch_id), DELETE ON iam.branch_grant TO etutor_staff_branch_access;

CREATE FUNCTION iam.set_staff_branch_access(actor uuid, target uuid, branch uuid, enabled boolean)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    school uuid := nullif(current_setting('app.tenant_id', true), '')::uuid;
BEGIN
    IF target = actor OR NOT EXISTS (
        SELECT 1 FROM iam.membership m JOIN iam.membership_role mr
          ON (mr.tenant_id, mr.membership_id) = (m.tenant_id, m.id)
        JOIN iam.role_permission rp ON (rp.tenant_id, rp.role_id) = (mr.tenant_id, mr.role_id)
        WHERE m.tenant_id = school AND m.id = actor AND m.status = 'ACTIVE'
          AND rp.permission_code = 'iam.branch.manage'
    ) THEN
        RAISE EXCEPTION 'Staff branch management permission required' USING ERRCODE = '42501';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM iam.branch_grant g
        WHERE g.tenant_id = school AND g.membership_id = actor AND g.branch_id = branch
    ) OR NOT EXISTS (
        SELECT 1 FROM iam.membership m
        WHERE m.tenant_id = school AND m.id = target AND (NOT enabled OR m.status = 'ACTIVE')
    ) THEN
        RAISE EXCEPTION 'Staff member or branch unavailable' USING ERRCODE = '23503';
    END IF;
    IF enabled THEN
        INSERT INTO iam.branch_grant (tenant_id, membership_id, branch_id)
        VALUES (school, target, branch) ON CONFLICT DO NOTHING;
    ELSE
        DELETE FROM iam.branch_grant g
        WHERE g.tenant_id = school AND g.membership_id = target AND g.branch_id = branch;
    END IF;
    RETURN enabled;
END;
$$;

ALTER FUNCTION iam.set_staff_branch_access(uuid,uuid,uuid,boolean) OWNER TO etutor_staff_branch_access;
REVOKE CREATE ON SCHEMA iam FROM etutor_staff_branch_access;
REVOKE ALL ON FUNCTION iam.set_staff_branch_access(uuid,uuid,uuid,boolean) FROM PUBLIC;
