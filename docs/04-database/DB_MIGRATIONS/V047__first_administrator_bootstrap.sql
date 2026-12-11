ALTER TABLE platform.provisioning_actor
    ADD COLUMN can_bootstrap_admin boolean NOT NULL DEFAULT false;

ALTER TABLE iam.admin_invitation
    ALTER COLUMN invited_by DROP NOT NULL,
    ADD COLUMN bootstrap_issuer text,
    ADD COLUMN bootstrap_subject text,
    ADD CONSTRAINT admin_invitation_source_check CHECK (
        (invited_by IS NOT NULL AND bootstrap_issuer IS NULL AND bootstrap_subject IS NULL)
        OR (invited_by IS NULL AND bootstrap_issuer IS NOT NULL AND bootstrap_subject IS NOT NULL)
    );
CREATE UNIQUE INDEX admin_invitation_bootstrap_per_tenant
    ON iam.admin_invitation (tenant_id) WHERE invited_by IS NULL;

CREATE FUNCTION iam.guard_bootstrap_invitation_source() RETURNS trigger
LANGUAGE plpgsql SET search_path = pg_catalog AS $$
BEGIN
    IF NEW.invited_by IS NULL AND current_user <> 'etutor_onboarding_owner' THEN
        RAISE EXCEPTION 'Bootstrap invitations require the platform function' USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER guard_bootstrap_invitation_source BEFORE INSERT ON iam.admin_invitation
    FOR EACH ROW EXECUTE FUNCTION iam.guard_bootstrap_invitation_source();
REVOKE ALL ON FUNCTION iam.guard_bootstrap_invitation_source() FROM PUBLIC;

GRANT CREATE ON SCHEMA platform TO etutor_onboarding_owner;
GRANT USAGE ON SCHEMA iam TO etutor_onboarding_owner;
GRANT SELECT (tenant_id), INSERT (tenant_id, id, code) ON iam.role TO etutor_onboarding_owner;
GRANT INSERT (tenant_id, role_id, permission_code) ON iam.role_permission TO etutor_onboarding_owner;
GRANT SELECT (tenant_id) ON iam.membership TO etutor_onboarding_owner;
GRANT SELECT (tenant_id, id, email, invited_by),
    INSERT (tenant_id, id, email, bootstrap_issuer, bootstrap_subject)
    ON iam.admin_invitation TO etutor_onboarding_owner;

CREATE FUNCTION platform.bootstrap_first_administrator(
    actor_issuer text, actor_subject text, target_id uuid, recipient_email text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog SET app.tenant_id = '' AS $$
DECLARE
    tenant_status text;
    saved_id uuid;
    saved_email text;
    role_id uuid;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM platform.provisioning_actor
        WHERE issuer = actor_issuer AND subject = actor_subject AND enabled AND can_bootstrap_admin
    ) THEN
        RAISE EXCEPTION 'Platform bootstrap permission required' USING ERRCODE = '42501';
    END IF;
    IF recipient_email IS NULL OR length(btrim(recipient_email)) NOT BETWEEN 1 AND 254 THEN
        RAISE EXCEPTION 'Invalid administrator recipient' USING ERRCODE = '22023';
    END IF;

    -- Serialize bootstrap with activation and other bootstrap calls for this school.
    SELECT status INTO tenant_status FROM platform.tenant WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Tenant unavailable' USING ERRCODE = 'P0002';
    END IF;
    IF tenant_status <> 'ACTIVE' THEN
        RAISE EXCEPTION 'Tenant must be active' USING ERRCODE = '23514';
    END IF;

    PERFORM set_config('app.tenant_id', target_id::text, true);
    SELECT id, email INTO saved_id, saved_email
    FROM iam.admin_invitation WHERE tenant_id = target_id AND invited_by IS NULL;
    IF FOUND THEN
        IF lower(saved_email) = lower(recipient_email) THEN
            RETURN saved_id;
        END IF;
        RAISE EXCEPTION 'First administrator already nominated' USING ERRCODE = '23505';
    END IF;
    IF EXISTS (SELECT 1 FROM iam.membership WHERE tenant_id = target_id) THEN
        RAISE EXCEPTION 'Tenant already has memberships' USING ERRCODE = '23514';
    END IF;

    role_id := gen_random_uuid();
    -- Tenant-specific role configuration takes precedence when it already exists.
    INSERT INTO iam.role(tenant_id, id, code)
    VALUES (target_id, role_id, 'INSTITUTION_ADMIN') ON CONFLICT DO NOTHING;
    IF FOUND THEN
        INSERT INTO iam.role_permission(tenant_id, role_id, permission_code)
        SELECT target_id, role_id, permission FROM unnest(ARRAY[
            'iam.admin.invite', 'institution.branch.create', 'academic.year.create',
            'academic.program.create', 'academic.group.create', 'academic.capacity.manage'
        ]) AS permissions(permission);
    END IF;

    saved_id := gen_random_uuid();
    INSERT INTO iam.admin_invitation(tenant_id, id, email, bootstrap_issuer, bootstrap_subject)
    VALUES (target_id, saved_id, recipient_email, actor_issuer, actor_subject);
    RETURN saved_id;
END;
$$;

ALTER FUNCTION platform.bootstrap_first_administrator(text,text,uuid,text) OWNER TO etutor_onboarding_owner;
REVOKE CREATE ON SCHEMA platform FROM etutor_onboarding_owner;
REVOKE ALL ON FUNCTION platform.bootstrap_first_administrator(text,text,uuid,text) FROM PUBLIC;
