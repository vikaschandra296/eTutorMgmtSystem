CREATE SCHEMA platform;
CREATE SCHEMA institution;
CREATE SCHEMA iam;
CREATE SCHEMA integration;

CREATE TABLE platform.tenant (
 id uuid PRIMARY KEY,
 slug text NOT NULL UNIQUE CHECK (slug ~ '^[a-z0-9][a-z0-9-]{1,62}$'),
 display_name text NOT NULL CHECK (length(trim(display_name)) BETWEEN 1 AND 200),
 status text NOT NULL CHECK (status IN ('PROVISIONING','ACTIVE','SUSPENDED')),
 version bigint NOT NULL DEFAULT 0 CHECK (version >= 0),
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE institution.branch (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),
 id uuid NOT NULL,
 code text NOT NULL CHECK (length(trim(code)) BETWEEN 1 AND 40),
 name text NOT NULL CHECK (length(trim(name)) BETWEEN 1 AND 200),
 status text NOT NULL CHECK (status IN ('ACTIVE','CLOSING','INACTIVE')),
 version bigint NOT NULL DEFAULT 0,
 PRIMARY KEY (tenant_id,id), UNIQUE (tenant_id,code)
);
CREATE TABLE iam.membership (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),
 id uuid NOT NULL,
 issuer text NOT NULL, subject text NOT NULL,
 status text NOT NULL CHECK (status IN ('INVITED','ACTIVE','REVOKED')),
 version bigint NOT NULL DEFAULT 0,
 PRIMARY KEY (tenant_id,id), UNIQUE (tenant_id,issuer,subject)
);
CREATE TABLE iam.role (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),
 id uuid NOT NULL, code text NOT NULL,
 PRIMARY KEY (tenant_id,id), UNIQUE (tenant_id,code)
);
CREATE TABLE iam.role_permission (
 tenant_id uuid NOT NULL, role_id uuid NOT NULL, permission_code text NOT NULL,
 PRIMARY KEY (tenant_id,role_id,permission_code),
 FOREIGN KEY (tenant_id,role_id) REFERENCES iam.role(tenant_id,id)
);
CREATE TABLE iam.membership_role (
 tenant_id uuid NOT NULL, membership_id uuid NOT NULL, role_id uuid NOT NULL,
 PRIMARY KEY (tenant_id,membership_id,role_id),
 FOREIGN KEY (tenant_id,membership_id) REFERENCES iam.membership(tenant_id,id),
 FOREIGN KEY (tenant_id,role_id) REFERENCES iam.role(tenant_id,id)
);
CREATE TABLE iam.branch_grant (
 tenant_id uuid NOT NULL, membership_id uuid NOT NULL, branch_id uuid NOT NULL,
 PRIMARY KEY (tenant_id,membership_id,branch_id),
 FOREIGN KEY (tenant_id,membership_id) REFERENCES iam.membership(tenant_id,id),
 FOREIGN KEY (tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id)
);
CREATE TABLE platform.entitlement (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),
 id uuid NOT NULL, module_code text NOT NULL CHECK (module_code ~ '^M(0[1-9]|[1-3][0-9]|40)$'),
 valid_from timestamptz NOT NULL, valid_until timestamptz,
 CHECK (valid_until IS NULL OR valid_until > valid_from),
 PRIMARY KEY (tenant_id,id)
);
CREATE UNIQUE INDEX entitlement_open ON platform.entitlement(tenant_id,module_code) WHERE valid_until IS NULL;
CREATE TABLE integration.outbox (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),
 event_id uuid NOT NULL, aggregate_id uuid NOT NULL, aggregate_version bigint NOT NULL,
 event_type text NOT NULL, schema_version integer NOT NULL CHECK (schema_version > 0),
 payload jsonb NOT NULL, occurred_at timestamptz NOT NULL DEFAULT now(), published_at timestamptz,
 PRIMARY KEY (tenant_id,event_id)
);
CREATE INDEX outbox_pending ON integration.outbox(tenant_id,occurred_at) WHERE published_at IS NULL;
CREATE TABLE integration.audit (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),
 id uuid NOT NULL, actor_subject text NOT NULL, action text NOT NULL,
 resource_id uuid, occurred_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY (tenant_id,id)
);
DO $$
DECLARE t regclass;
BEGIN
 FOREACH t IN ARRAY ARRAY['institution.branch','iam.membership','iam.role','iam.role_permission','iam.membership_role','iam.branch_grant','platform.entitlement','integration.outbox','integration.audit']::regclass[]
 LOOP
  EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
  EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
  EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
-- Tenant registry is restricted to platform roles; do not grant tenant runtime access.
-- Runtime role grants, audit immutability grants and outbox relay privileges are pending.
