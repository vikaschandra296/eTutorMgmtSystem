CREATE TABLE iam.admin_invitation (
    tenant_id uuid NOT NULL REFERENCES platform.tenant(id),
    id uuid NOT NULL,
    invited_by uuid NOT NULL,
    email text NOT NULL CHECK (length(email) BETWEEN 1 AND 254),
    status text NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'ACCEPTED', 'REVOKED')),
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (tenant_id, id),
    FOREIGN KEY (tenant_id, invited_by) REFERENCES iam.membership(tenant_id, id)
);
CREATE UNIQUE INDEX admin_invitation_pending_email
    ON iam.admin_invitation (tenant_id, lower(email)) WHERE status = 'PENDING';
ALTER TABLE iam.admin_invitation ENABLE ROW LEVEL SECURITY;
ALTER TABLE iam.admin_invitation FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON iam.admin_invitation
    USING (tenant_id = nullif(current_setting('app.tenant_id', true), '')::uuid)
    WITH CHECK (tenant_id = nullif(current_setting('app.tenant_id', true), '')::uuid);

CREATE TABLE platform.provisioning_actor (
    issuer text NOT NULL CHECK (length(issuer) > 0),
    subject text NOT NULL CHECK (length(subject) > 0),
    enabled boolean NOT NULL DEFAULT true,
    PRIMARY KEY (issuer, subject)
);
CREATE TABLE platform.provisioning_request (
    issuer text NOT NULL,
    subject text NOT NULL,
    idempotency_key text NOT NULL CHECK (length(idempotency_key) BETWEEN 1 AND 128),
    request_hash bytea NOT NULL CHECK (octet_length(request_hash) = 32),
    provisioned_tenant_id uuid UNIQUE REFERENCES platform.tenant(id),
    PRIMARY KEY (issuer, subject, idempotency_key),
    FOREIGN KEY (issuer, subject) REFERENCES platform.provisioning_actor(issuer, subject)
);

CREATE ROLE etutor_onboarding_owner NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
ALTER TABLE platform.provisioning_actor ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.provisioning_actor FORCE ROW LEVEL SECURITY;
CREATE POLICY provisioning_actor_read ON platform.provisioning_actor
    FOR SELECT TO etutor_onboarding_owner USING (true);
ALTER TABLE platform.provisioning_request ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.provisioning_request FORCE ROW LEVEL SECURITY;
CREATE POLICY provisioning_request_owner ON platform.provisioning_request
    TO etutor_onboarding_owner USING (true) WITH CHECK (true);

GRANT USAGE, CREATE ON SCHEMA platform TO etutor_onboarding_owner;
GRANT SELECT (id, status), INSERT (id, slug, display_name, status)
    ON platform.tenant TO etutor_onboarding_owner;
GRANT SELECT ON platform.provisioning_actor TO etutor_onboarding_owner;
GRANT SELECT, INSERT, UPDATE (provisioned_tenant_id) ON platform.provisioning_request TO etutor_onboarding_owner;

CREATE FUNCTION platform.active_runtime_tenant() RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog AS $$
    SELECT EXISTS (
        SELECT 1 FROM platform.tenant
        WHERE id = nullif(current_setting('app.tenant_id', true), '')::uuid AND status = 'ACTIVE'
    );
$$;

CREATE FUNCTION platform.request_tenant_provisioning(
    actor_issuer text, actor_subject text, request_key text, payload_hash bytea,
    requested_slug text, requested_name text
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    result_id uuid;
    saved_hash bytea;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM platform.provisioning_actor
        WHERE issuer = actor_issuer AND subject = actor_subject AND enabled
    ) THEN
        RAISE EXCEPTION 'Platform provisioning permission required' USING ERRCODE = '42501';
    END IF;

    INSERT INTO platform.provisioning_request (issuer, subject, idempotency_key, request_hash)
    VALUES (actor_issuer, actor_subject, request_key, payload_hash)
    ON CONFLICT (issuer, subject, idempotency_key) DO NOTHING;
    IF NOT FOUND THEN
        SELECT provisioned_tenant_id, request_hash INTO STRICT result_id, saved_hash
        FROM platform.provisioning_request
        WHERE issuer = actor_issuer AND subject = actor_subject AND idempotency_key = request_key;
        IF saved_hash <> payload_hash OR result_id IS NULL THEN
            RAISE EXCEPTION 'Provisioning request conflicts with the existing request' USING ERRCODE = '23505';
        END IF;
        RETURN result_id;
    END IF;

    result_id := gen_random_uuid();
    INSERT INTO platform.tenant (id, slug, display_name, status)
    VALUES (result_id, requested_slug, requested_name, 'PROVISIONING');
    UPDATE platform.provisioning_request SET provisioned_tenant_id = result_id
    WHERE issuer = actor_issuer AND subject = actor_subject AND idempotency_key = request_key;
    RETURN result_id;
END;
$$;

ALTER FUNCTION platform.active_runtime_tenant() OWNER TO etutor_onboarding_owner;
ALTER FUNCTION platform.request_tenant_provisioning(text,text,text,bytea,text,text) OWNER TO etutor_onboarding_owner;
REVOKE CREATE ON SCHEMA platform FROM etutor_onboarding_owner;
REVOKE ALL ON FUNCTION platform.active_runtime_tenant() FROM PUBLIC;
REVOKE ALL ON FUNCTION platform.request_tenant_provisioning(text,text,text,bytea,text,text) FROM PUBLIC;
