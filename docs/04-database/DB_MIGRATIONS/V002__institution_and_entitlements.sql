-- PostgreSQL 16 pilot migration; requires btree_gist extension availability.
CREATE EXTENSION IF NOT EXISTS btree_gist;
ALTER TABLE platform.entitlement ADD CONSTRAINT entitlement_no_overlap
 EXCLUDE USING gist (tenant_id WITH =, module_code WITH =,
 tstzrange(valid_from,valid_until,'[)') WITH &&);
CREATE TABLE institution.profile (
 tenant_id uuid PRIMARY KEY REFERENCES platform.tenant(id),
 legal_name text NOT NULL CHECK (length(trim(legal_name)) > 0),
 timezone text NOT NULL DEFAULT 'Asia/Kolkata',
 country_code char(2) NOT NULL DEFAULT 'IN',
 contact_email text,
 version bigint NOT NULL DEFAULT 0 CHECK (version >= 0)
);
CREATE TABLE institution.facility (
 tenant_id uuid NOT NULL, id uuid NOT NULL, branch_id uuid NOT NULL,
 code text NOT NULL, name text NOT NULL,
 capacity integer CHECK (capacity >= 0),
 active boolean NOT NULL DEFAULT true,
 PRIMARY KEY(tenant_id,id),
 UNIQUE(tenant_id,branch_id,code),
 FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id)
);
CREATE TABLE platform.subscription (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),
 id uuid NOT NULL, plan_code text NOT NULL,
 valid_from timestamptz NOT NULL, valid_until timestamptz,
 CHECK(valid_until IS NULL OR valid_until > valid_from),
 PRIMARY KEY(tenant_id,id),
 EXCLUDE USING gist (tenant_id WITH =, tstzrange(valid_from,valid_until,'[)') WITH &&)
);
DO $$
DECLARE t regclass;
BEGIN
 FOREACH t IN ARRAY ARRAY['institution.profile','institution.facility','platform.subscription']::regclass[]
 LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
