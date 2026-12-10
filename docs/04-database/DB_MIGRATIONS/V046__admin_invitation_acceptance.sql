ALTER TABLE iam.admin_invitation
    ADD COLUMN accepted_membership_id uuid,
    ADD COLUMN accepted_at timestamptz,
    ADD FOREIGN KEY (tenant_id, accepted_membership_id) REFERENCES iam.membership(tenant_id, id),
    ADD CHECK (
        (accepted_membership_id IS NULL AND accepted_at IS NULL)
        OR (status = 'ACCEPTED' AND accepted_membership_id IS NOT NULL AND accepted_at IS NOT NULL)
    );

CREATE ROLE etutor_invitation_acceptor NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA iam TO etutor_invitation_acceptor;
GRANT USAGE ON SCHEMA platform TO etutor_invitation_acceptor;
GRANT EXECUTE ON FUNCTION platform.active_runtime_tenant() TO etutor_invitation_acceptor;
GRANT SELECT ON iam.admin_invitation, iam.membership, iam.role TO etutor_invitation_acceptor;
GRANT UPDATE (status, accepted_membership_id, accepted_at) ON iam.admin_invitation TO etutor_invitation_acceptor;
GRANT INSERT (tenant_id, id, issuer, subject, status) ON iam.membership TO etutor_invitation_acceptor;
GRANT INSERT ON iam.membership_role TO etutor_invitation_acceptor;

CREATE FUNCTION iam.accept_admin_invitation(
    invitation uuid, actor_issuer text, actor_subject text, verified_email text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    tenant uuid := nullif(current_setting('app.tenant_id', true), '')::uuid;
    invite iam.admin_invitation%ROWTYPE;
    member uuid;
    member_status text;
    admin_role uuid;
BEGIN
    IF NOT platform.active_runtime_tenant() THEN
        RAISE EXCEPTION 'Invitation unavailable' USING ERRCODE = 'P0002';
    END IF;
    SELECT * INTO invite FROM iam.admin_invitation
    WHERE tenant_id = tenant AND id = invitation AND lower(email) = lower(verified_email)
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invitation unavailable' USING ERRCODE = 'P0002';
    END IF;

    SELECT id, status INTO member, member_status FROM iam.membership
    WHERE tenant_id = tenant AND issuer = actor_issuer AND subject = actor_subject;
    IF invite.status = 'ACCEPTED' AND invite.accepted_membership_id = member AND member_status = 'ACTIVE' THEN
        RETURN member;
    END IF;
    IF invite.status <> 'PENDING' OR invite.created_at + interval '7 days' <= clock_timestamp()
        OR (member IS NOT NULL AND member_status <> 'ACTIVE') THEN
        RAISE EXCEPTION 'Invitation cannot be accepted' USING ERRCODE = '23514';
    END IF;

    SELECT id INTO admin_role FROM iam.role WHERE tenant_id = tenant AND code = 'INSTITUTION_ADMIN';
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Administrator role is not configured' USING ERRCODE = '23514';
    END IF;

    IF member IS NULL THEN
        INSERT INTO iam.membership(tenant_id, id, issuer, subject, status)
        VALUES (tenant, gen_random_uuid(), actor_issuer, actor_subject, 'ACTIVE')
        ON CONFLICT (tenant_id, issuer, subject) DO NOTHING;
        SELECT id, status INTO STRICT member, member_status FROM iam.membership
        WHERE tenant_id = tenant AND issuer = actor_issuer AND subject = actor_subject;
        IF member_status <> 'ACTIVE' THEN
            RAISE EXCEPTION 'Membership cannot be activated' USING ERRCODE = '23514';
        END IF;
    END IF;

    INSERT INTO iam.membership_role(tenant_id, membership_id, role_id)
    VALUES (tenant, member, admin_role) ON CONFLICT DO NOTHING;
    UPDATE iam.admin_invitation SET status = 'ACCEPTED', accepted_membership_id = member, accepted_at = clock_timestamp()
    WHERE tenant_id = tenant AND id = invitation;
    RETURN member;
END;
$$;

ALTER FUNCTION iam.accept_admin_invitation(uuid,text,text,text) OWNER TO etutor_invitation_acceptor;
REVOKE CREATE ON SCHEMA iam FROM etutor_invitation_acceptor;
REVOKE ALL ON FUNCTION iam.accept_admin_invitation(uuid,text,text,text) FROM PUBLIC;
