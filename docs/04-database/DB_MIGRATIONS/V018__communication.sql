CREATE SCHEMA communication;
CREATE TABLE communication.template (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id), id uuid NOT NULL, code text NOT NULL CHECK(length(trim(code))>0), revision integer NOT NULL CHECK(revision>0), channel text NOT NULL CHECK(channel IN ('EMAIL','SMS','PUSH','IN_APP')), locale text NOT NULL DEFAULT 'en-IN', subject text, body text NOT NULL CHECK(length(trim(body))>0), status text NOT NULL CHECK(status IN ('DRAFT','PUBLISHED','RETIRED')), PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,code,channel,locale,revision), UNIQUE(tenant_id,id,channel)
);
CREATE TABLE communication.announcement (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id), id uuid NOT NULL, branch_id uuid, title text NOT NULL CHECK(length(trim(title))>0), body text NOT NULL CHECK(length(trim(body))>0), created_by uuid NOT NULL, status text NOT NULL CHECK(status IN ('DRAFT','PUBLISHED','WITHDRAWN')), published_at timestamptz, expires_at timestamptz, CHECK(status<>'PUBLISHED' OR published_at IS NOT NULL), CHECK(expires_at IS NULL OR (published_at IS NOT NULL AND expires_at>published_at)), PRIMARY KEY(tenant_id,id), FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id), FOREIGN KEY(tenant_id,created_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE communication.announcement_recipient (
 tenant_id uuid NOT NULL, announcement_id uuid NOT NULL, membership_id uuid NOT NULL, read_at timestamptz, PRIMARY KEY(tenant_id,announcement_id,membership_id), FOREIGN KEY(tenant_id,announcement_id) REFERENCES communication.announcement(tenant_id,id), FOREIGN KEY(tenant_id,membership_id) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE communication.preference (
 tenant_id uuid NOT NULL, membership_id uuid NOT NULL, channel text NOT NULL CHECK(channel IN ('EMAIL','SMS','PUSH','IN_APP')), topic text NOT NULL CHECK(length(trim(topic))>0), enabled boolean NOT NULL DEFAULT false, updated_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(tenant_id,membership_id,channel,topic), FOREIGN KEY(tenant_id,membership_id) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE communication.campaign (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id), id uuid NOT NULL, branch_id uuid, template_id uuid NOT NULL, channel text NOT NULL, topic text NOT NULL CHECK(length(trim(topic))>0), created_by uuid NOT NULL, idempotency_key text NOT NULL CHECK(length(trim(idempotency_key))>0), scheduled_at timestamptz NOT NULL, status text NOT NULL CHECK(status IN ('DRAFT','QUEUED','PROCESSING','COMPLETED','CANCELLED')), PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,idempotency_key), UNIQUE(tenant_id,id,channel), FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id), FOREIGN KEY(tenant_id,template_id,channel) REFERENCES communication.template(tenant_id,id,channel), FOREIGN KEY(tenant_id,created_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE communication.delivery (
 tenant_id uuid NOT NULL, id uuid NOT NULL, campaign_id uuid NOT NULL, membership_id uuid NOT NULL, channel text NOT NULL, status text NOT NULL CHECK(status IN ('PENDING','SENDING','SENT','DELIVERED','FAILED','SUPPRESSED','CANCELLED')), next_attempt_at timestamptz NOT NULL DEFAULT now(), delivered_at timestamptz, CHECK((status='DELIVERED')=(delivered_at IS NOT NULL)), PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,campaign_id,membership_id), FOREIGN KEY(tenant_id,campaign_id,channel) REFERENCES communication.campaign(tenant_id,id,channel), FOREIGN KEY(tenant_id,membership_id) REFERENCES iam.membership(tenant_id,id)
);
CREATE TABLE communication.delivery_attempt (
 tenant_id uuid NOT NULL, delivery_id uuid NOT NULL, attempt_no integer NOT NULL CHECK(attempt_no>0), provider text NOT NULL CHECK(length(trim(provider))>0), provider_account text NOT NULL CHECK(length(trim(provider_account))>0), provider_reference text, attempted_at timestamptz NOT NULL DEFAULT now(), outcome text NOT NULL CHECK(outcome IN ('ACCEPTED','RETRYABLE_FAILURE','PERMANENT_FAILURE','UNKNOWN')), error_code text, CHECK(outcome<>'ACCEPTED' OR provider_reference IS NOT NULL), PRIMARY KEY(tenant_id,delivery_id,attempt_no), UNIQUE(tenant_id,provider,provider_account,provider_reference), FOREIGN KEY(tenant_id,delivery_id) REFERENCES communication.delivery(tenant_id,id)
);
CREATE TABLE communication.provider_event (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id), id uuid NOT NULL, provider text NOT NULL, provider_account text NOT NULL, external_event_id text NOT NULL CHECK(length(trim(external_event_id))>0), delivery_id uuid NOT NULL, event_kind text NOT NULL CHECK(event_kind IN ('DELIVERED','BOUNCED','FAILED','READ')), received_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(tenant_id,id), UNIQUE(tenant_id,provider,provider_account,external_event_id), FOREIGN KEY(tenant_id,delivery_id) REFERENCES communication.delivery(tenant_id,id)
);
CREATE INDEX communication_pending_delivery ON communication.delivery(tenant_id,next_attempt_at,id) WHERE status='PENDING';
CREATE INDEX communication_member_inbox ON communication.announcement_recipient(tenant_id,membership_id,announcement_id);
CREATE INDEX communication_campaign_schedule ON communication.campaign(tenant_id,scheduled_at,id) WHERE status='QUEUED';
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['communication.template','communication.announcement','communication.announcement_recipient','communication.preference','communication.campaign','communication.delivery','communication.delivery_attempt','communication.provider_event']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
REVOKE ALL ON SCHEMA communication FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA communication FROM PUBLIC;
