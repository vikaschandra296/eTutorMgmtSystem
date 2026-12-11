ALTER TABLE integration.outbox
    ADD COLUMN invitation_delivery_state text CHECK (invitation_delivery_state IN ('SENT','SKIPPED','FAILED')),
    ADD COLUMN invitation_delivery_attempts integer NOT NULL DEFAULT 0,
    ADD COLUMN invitation_first_attempt_at timestamptz,
    ADD COLUMN invitation_next_attempt_at timestamptz,
    ADD COLUMN invitation_claim_token uuid,
    ADD CONSTRAINT invitation_delivery_scope CHECK (
        event_type = 'AdminInvitationDeliveryRequested'
        OR (invitation_delivery_state IS NULL AND invitation_delivery_attempts = 0
            AND invitation_first_attempt_at IS NULL AND invitation_next_attempt_at IS NULL
            AND invitation_claim_token IS NULL)
    );

CREATE INDEX invitation_delivery_pending ON integration.outbox (occurred_at, tenant_id, event_id)
    WHERE event_type = 'AdminInvitationDeliveryRequested' AND schema_version = 1
      AND invitation_delivery_state IS NULL;

CREATE ROLE etutor_invitation_relay NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA integration TO etutor_invitation_relay;
GRANT USAGE ON SCHEMA iam TO etutor_invitation_relay;
GRANT EXECUTE ON FUNCTION iam.pending_admin_invitation_email(uuid) TO etutor_invitation_relay;
GRANT SELECT (
    tenant_id, event_id, aggregate_id, event_type, schema_version, occurred_at, invitation_delivery_state,
    invitation_delivery_attempts, invitation_first_attempt_at, invitation_next_attempt_at, invitation_claim_token
) ON integration.outbox TO etutor_invitation_relay;
GRANT UPDATE (
    invitation_delivery_state, invitation_delivery_attempts, invitation_first_attempt_at,
    invitation_next_attempt_at, invitation_claim_token
) ON integration.outbox TO etutor_invitation_relay;

CREATE POLICY invitation_relay_read ON integration.outbox FOR SELECT TO etutor_invitation_relay
    USING (event_type = 'AdminInvitationDeliveryRequested' AND schema_version = 1);
CREATE POLICY invitation_relay_update ON integration.outbox FOR UPDATE TO etutor_invitation_relay
    USING (event_type = 'AdminInvitationDeliveryRequested' AND schema_version = 1)
    WITH CHECK (event_type = 'AdminInvitationDeliveryRequested' AND schema_version = 1);

CREATE FUNCTION integration.claim_invitation_email()
RETURNS TABLE (tenant_id uuid, event_id uuid, claim_token uuid)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog SET app.tenant_id = '' AS $$
DECLARE
    started timestamptz := clock_timestamp();
BEGIN
    -- Expired leases allow retry. Cap the retry horizon below the provider's deduplication window.
    UPDATE integration.outbox o
    SET invitation_delivery_state = 'FAILED', invitation_claim_token = NULL
    WHERE o.event_type = 'AdminInvitationDeliveryRequested' AND o.schema_version = 1
      AND o.invitation_delivery_state IS NULL
      AND o.invitation_next_attempt_at <= started
      AND (o.invitation_delivery_attempts >= 6 OR o.invitation_first_attempt_at <= started - interval '12 hours');

    RETURN QUERY
    WITH next_event AS (
        SELECT o.tenant_id, o.event_id FROM integration.outbox o
        WHERE o.event_type = 'AdminInvitationDeliveryRequested' AND o.schema_version = 1
          AND o.invitation_delivery_state IS NULL AND o.event_id = o.aggregate_id
          AND (o.invitation_next_attempt_at IS NULL OR o.invitation_next_attempt_at <= started)
        ORDER BY o.occurred_at, o.tenant_id, o.event_id
        LIMIT 1 FOR UPDATE SKIP LOCKED
    )
    UPDATE integration.outbox o
    SET invitation_claim_token = gen_random_uuid(),
        invitation_first_attempt_at = coalesce(o.invitation_first_attempt_at, started),
        invitation_delivery_attempts = o.invitation_delivery_attempts + 1,
        invitation_next_attempt_at = started + interval '90 seconds'
    FROM next_event n WHERE o.tenant_id = n.tenant_id AND o.event_id = n.event_id
    RETURNING o.tenant_id, o.event_id, o.invitation_claim_token;
END;
$$;

CREATE FUNCTION integration.invitation_email_recipient(target_tenant uuid, target_event uuid, token uuid)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog SET app.tenant_id = '' AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM integration.outbox o
        WHERE o.tenant_id = target_tenant AND o.event_id = target_event
          AND o.event_type = 'AdminInvitationDeliveryRequested' AND o.schema_version = 1
          AND o.invitation_claim_token = token AND o.invitation_delivery_state IS NULL
          AND o.invitation_next_attempt_at > clock_timestamp()
    ) THEN
        RETURN NULL;
    END IF;
    PERFORM set_config('app.tenant_id', target_tenant::text, true);
    RETURN iam.pending_admin_invitation_email(target_event);
END;
$$;

CREATE FUNCTION integration.finish_invitation_email(target_tenant uuid, target_event uuid, token uuid, outcome text)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = pg_catalog SET app.tenant_id = '' AS $$
BEGIN
    IF outcome IS NULL OR outcome NOT IN ('SENT','SKIPPED','FAILED','RETRY') THEN
        RAISE EXCEPTION 'Invalid invitation email outcome' USING ERRCODE = '22023';
    END IF;
    UPDATE integration.outbox o
    SET invitation_delivery_state = CASE
            WHEN outcome <> 'RETRY' THEN outcome
            WHEN o.invitation_delivery_attempts >= 6 THEN 'FAILED'
            ELSE NULL END,
        invitation_claim_token = NULL,
        invitation_next_attempt_at = CASE WHEN outcome = 'RETRY' THEN
            clock_timestamp() + interval '30 seconds' * (1 << (o.invitation_delivery_attempts - 1))
            ELSE NULL END
    WHERE o.tenant_id = target_tenant AND o.event_id = target_event
      AND o.event_type = 'AdminInvitationDeliveryRequested' AND o.schema_version = 1
      AND o.invitation_claim_token = token AND o.invitation_delivery_state IS NULL
      AND o.invitation_next_attempt_at > clock_timestamp();
    RETURN FOUND;
END;
$$;

ALTER FUNCTION integration.claim_invitation_email() OWNER TO etutor_invitation_relay;
ALTER FUNCTION integration.invitation_email_recipient(uuid,uuid,uuid) OWNER TO etutor_invitation_relay;
ALTER FUNCTION integration.finish_invitation_email(uuid,uuid,uuid,text) OWNER TO etutor_invitation_relay;
REVOKE CREATE ON SCHEMA integration FROM etutor_invitation_relay;
REVOKE ALL ON FUNCTION integration.claim_invitation_email(),
    integration.invitation_email_recipient(uuid,uuid,uuid),
    integration.finish_invitation_email(uuid,uuid,uuid,text) FROM PUBLIC;
