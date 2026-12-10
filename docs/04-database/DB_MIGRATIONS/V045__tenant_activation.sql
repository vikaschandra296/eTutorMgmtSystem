ALTER TABLE platform.provisioning_actor
    ADD COLUMN can_activate boolean NOT NULL DEFAULT false;

GRANT CREATE ON SCHEMA platform TO etutor_onboarding_owner;
GRANT SELECT (version), UPDATE (status, version) ON platform.tenant TO etutor_onboarding_owner;

CREATE FUNCTION platform.activate_tenant(actor_issuer text, actor_subject text, target_id uuid)
RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog AS $$
DECLARE
    current_status text;
    current_version bigint;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM platform.provisioning_actor
        WHERE issuer = actor_issuer AND subject = actor_subject AND enabled AND can_activate
    ) THEN
        RAISE EXCEPTION 'Platform activation permission required' USING ERRCODE = '42501';
    END IF;

    SELECT status, version INTO current_status, current_version
    FROM platform.tenant WHERE id = target_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Tenant unavailable' USING ERRCODE = 'P0002';
    END IF;
    IF current_status = 'ACTIVE' THEN
        RETURN current_version;
    END IF;
    IF current_status <> 'PROVISIONING' THEN
        RAISE EXCEPTION 'Tenant is not eligible for activation' USING ERRCODE = '23514';
    END IF;

    UPDATE platform.tenant SET status = 'ACTIVE', version = version + 1
    WHERE id = target_id RETURNING version INTO current_version;
    RETURN current_version;
END;
$$;

ALTER FUNCTION platform.activate_tenant(text,text,uuid) OWNER TO etutor_onboarding_owner;
REVOKE CREATE ON SCHEMA platform FROM etutor_onboarding_owner;
REVOKE ALL ON FUNCTION platform.activate_tenant(text,text,uuid) FROM PUBLIC;
