ALTER TABLE integration.idempotency_request
    ADD COLUMN response_body jsonb,
    ADD CONSTRAINT idempotency_response_body_check
        CHECK (response_body IS NULL OR (status = 'COMPLETED' AND jsonb_typeof(response_body) = 'object'));
