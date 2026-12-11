-- Queue a versioned event with an opaque invitation identifier. The dispatch
-- consumer resolves the address only while the current invitation is eligible.
GRANT USAGE ON SCHEMA integration TO etutor_invitation_acceptor;
GRANT INSERT (tenant_id, event_id, aggregate_id, aggregate_version, event_type, schema_version, payload, occurred_at)
    ON integration.outbox TO etutor_invitation_acceptor;
GRANT CREATE ON SCHEMA iam TO etutor_invitation_acceptor;

CREATE FUNCTION iam.queue_admin_invitation_delivery() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
BEGIN
    INSERT INTO integration.outbox(
        tenant_id, event_id, aggregate_id, aggregate_version, event_type, schema_version, payload, occurred_at
    ) VALUES (
        NEW.tenant_id, NEW.id, NEW.id, 1, 'AdminInvitationDeliveryRequested', 1,
        jsonb_build_object('invitationId', NEW.id), clock_timestamp()
    );
    RETURN NEW;
END;
$$;
ALTER FUNCTION iam.queue_admin_invitation_delivery() OWNER TO etutor_invitation_acceptor;
REVOKE ALL ON FUNCTION iam.queue_admin_invitation_delivery() FROM PUBLIC;

CREATE TRIGGER admin_invitation_delivery
    AFTER INSERT OR UPDATE OF id ON iam.admin_invitation
    FOR EACH ROW WHEN (NEW.status = 'PENDING') EXECUTE FUNCTION iam.queue_admin_invitation_delivery();

-- Existing, still-actionable invitations participate in the same delivery queue.
INSERT INTO integration.outbox(
    tenant_id, event_id, aggregate_id, aggregate_version, event_type, schema_version, payload
)
SELECT i.tenant_id, i.id, i.id, 1, 'AdminInvitationDeliveryRequested', 1, jsonb_build_object('invitationId', i.id)
FROM iam.admin_invitation i JOIN platform.tenant t ON t.id = i.tenant_id
WHERE i.status = 'PENDING' AND t.status = 'ACTIVE' AND i.created_at + interval '7 days' > clock_timestamp();

GRANT UPDATE (id, created_at) ON iam.admin_invitation TO etutor_invitation_acceptor;
CREATE FUNCTION iam.reissue_expired_admin_invitation(previous_id uuid) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    scoped_tenant uuid := nullif(current_setting('app.tenant_id', true), '')::uuid;
    invitation_status text;
    issued_at timestamptz;
    replacement_id uuid := gen_random_uuid();
BEGIN
    IF NOT platform.active_runtime_tenant() THEN
        RAISE EXCEPTION 'Invitation unavailable' USING ERRCODE = 'P0002';
    END IF;

    SELECT status, created_at INTO invitation_status, issued_at
    FROM iam.admin_invitation
    WHERE tenant_id = scoped_tenant AND id = previous_id AND invited_by IS NOT NULL FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invitation unavailable' USING ERRCODE = 'P0002';
    END IF;
    IF invitation_status <> 'PENDING' OR issued_at + interval '7 days' > clock_timestamp() THEN
        RAISE EXCEPTION 'Only expired pending invitations can be reissued' USING ERRCODE = '23514';
    END IF;

    UPDATE iam.admin_invitation SET id = replacement_id, created_at = clock_timestamp()
    WHERE tenant_id = scoped_tenant AND id = previous_id;
    RETURN replacement_id;
END;
$$;
ALTER FUNCTION iam.reissue_expired_admin_invitation(uuid) OWNER TO etutor_invitation_acceptor;
REVOKE ALL ON FUNCTION iam.reissue_expired_admin_invitation(uuid) FROM PUBLIC;

-- Grant only to a dispatch consumer. No ordinary app or outbox role needs
-- direct SELECT on invitation addresses to publish the event.
CREATE FUNCTION iam.pending_admin_invitation_email(invitation_id uuid) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT i.email FROM iam.admin_invitation i
    WHERE i.tenant_id = nullif(current_setting('app.tenant_id', true), '')::uuid
      AND i.id = invitation_id AND i.status = 'PENDING'
      AND i.created_at + interval '7 days' > statement_timestamp()
      AND platform.active_runtime_tenant();
$$;
ALTER FUNCTION iam.pending_admin_invitation_email(uuid) OWNER TO etutor_invitation_acceptor;
REVOKE ALL ON FUNCTION iam.pending_admin_invitation_email(uuid) FROM PUBLIC;
REVOKE CREATE ON SCHEMA iam FROM etutor_invitation_acceptor;

GRANT SELECT (status, created_at), UPDATE (id, created_at) ON iam.admin_invitation TO etutor_onboarding_owner;

CREATE OR REPLACE FUNCTION platform.bootstrap_first_administrator(
    actor_issuer text, actor_subject text, target_id uuid, recipient_email text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog SET app.tenant_id = '' AS $$
DECLARE
    tenant_status text;
    saved_id uuid;
    saved_email text;
    saved_status text;
    saved_created_at timestamptz;
    replacement_id uuid;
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
    SELECT id, email, status, created_at INTO saved_id, saved_email, saved_status, saved_created_at
    FROM iam.admin_invitation WHERE tenant_id = target_id AND invited_by IS NULL FOR UPDATE;
    IF FOUND THEN
        IF lower(saved_email) <> lower(recipient_email) THEN
            RAISE EXCEPTION 'First administrator already nominated' USING ERRCODE = '23505';
        END IF;
        IF saved_status = 'REVOKED' THEN
            RAISE EXCEPTION 'First administrator invitation was revoked' USING ERRCODE = '23514';
        END IF;
        IF saved_status = 'PENDING' AND saved_created_at + interval '7 days' <= clock_timestamp() THEN
            replacement_id := gen_random_uuid();
            UPDATE iam.admin_invitation SET id = replacement_id, created_at = clock_timestamp()
            WHERE tenant_id = target_id AND id = saved_id;
            RETURN replacement_id;
        END IF;
        RETURN saved_id;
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
