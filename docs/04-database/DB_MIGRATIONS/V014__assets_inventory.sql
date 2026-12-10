CREATE SCHEMA asset;
CREATE TABLE asset.category (
 tenant_id uuid NOT NULL REFERENCES platform.tenant(id),id uuid NOT NULL,code text NOT NULL,name text NOT NULL CHECK(length(trim(name))>0),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,code)
);
CREATE TABLE asset.equipment (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,category_id uuid NOT NULL,asset_tag text NOT NULL,name text NOT NULL CHECK(length(trim(name))>0),
 ownership text NOT NULL CHECK(ownership IN ('OWNED','RENTED')),acquired_on date NOT NULL,cost numeric(19,4) NOT NULL CHECK(cost>=0),currency char(3) NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 status text NOT NULL CHECK(status IN ('ACTIVE','MAINTENANCE','RETIRED','DISPOSED')),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,asset_tag),
 FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id),
 FOREIGN KEY(tenant_id,category_id) REFERENCES asset.category(tenant_id,id)
);
CREATE TABLE asset.custody (
 tenant_id uuid NOT NULL,id uuid NOT NULL,equipment_id uuid NOT NULL,employee_id uuid NOT NULL,starts_on date NOT NULL,ends_on date,
 CHECK(ends_on IS NULL OR ends_on>starts_on),PRIMARY KEY(tenant_id,id),
 FOREIGN KEY(tenant_id,equipment_id) REFERENCES asset.equipment(tenant_id,id),
 FOREIGN KEY(tenant_id,employee_id) REFERENCES hr.employee(tenant_id,id),
 EXCLUDE USING gist(tenant_id WITH =,equipment_id WITH =,daterange(starts_on,ends_on,'[)') WITH &&)
);
CREATE TABLE asset.service_contract (
 tenant_id uuid NOT NULL,id uuid NOT NULL,equipment_id uuid NOT NULL,provider_name text NOT NULL CHECK(length(trim(provider_name))>0),
 kind text NOT NULL CHECK(kind IN ('AMC','WARRANTY','RENTAL')),starts_on date NOT NULL,ends_on date NOT NULL CHECK(ends_on>starts_on),
 amount numeric(19,4) NOT NULL CHECK(amount>=0),currency char(3) NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 PRIMARY KEY(tenant_id,id),FOREIGN KEY(tenant_id,equipment_id) REFERENCES asset.equipment(tenant_id,id),
 EXCLUDE USING gist(tenant_id WITH =,equipment_id WITH =,kind WITH =,daterange(starts_on,ends_on,'[)') WITH &&)
);
CREATE TABLE asset.maintenance (
 tenant_id uuid NOT NULL,id uuid NOT NULL,equipment_id uuid NOT NULL,scheduled_on date NOT NULL,completed_on date,
 description text NOT NULL CHECK(length(trim(description))>0),status text NOT NULL CHECK(status IN ('PLANNED','IN_PROGRESS','COMPLETED','CANCELLED')),
 cost numeric(19,4) NOT NULL DEFAULT 0 CHECK(cost>=0),currency char(3) NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 CHECK(status<>'COMPLETED' OR completed_on IS NOT NULL),
 PRIMARY KEY(tenant_id,id),FOREIGN KEY(tenant_id,equipment_id) REFERENCES asset.equipment(tenant_id,id)
);
CREATE TABLE asset.disposal (
 tenant_id uuid NOT NULL,id uuid NOT NULL,equipment_id uuid NOT NULL,requested_by uuid NOT NULL,approved_by uuid,
 reason text NOT NULL CHECK(length(trim(reason))>0),status text NOT NULL CHECK(status IN ('REQUESTED','APPROVED','REJECTED','COMPLETED','CANCELLED')),
 disposed_on date,proceeds numeric(19,4) NOT NULL DEFAULT 0 CHECK(proceeds>=0),currency char(3) NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 CHECK(approved_by IS NULL OR approved_by<>requested_by),CHECK(status NOT IN ('APPROVED','COMPLETED') OR approved_by IS NOT NULL),
 CHECK(status<>'COMPLETED' OR disposed_on IS NOT NULL),PRIMARY KEY(tenant_id,id),
 FOREIGN KEY(tenant_id,equipment_id) REFERENCES asset.equipment(tenant_id,id),
 FOREIGN KEY(tenant_id,requested_by) REFERENCES iam.membership(tenant_id,id),
 FOREIGN KEY(tenant_id,approved_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE UNIQUE INDEX asset_disposal_active ON asset.disposal(tenant_id,equipment_id) WHERE status IN ('REQUESTED','APPROVED','COMPLETED');
CREATE TABLE asset.stock_item (
 tenant_id uuid NOT NULL,id uuid NOT NULL,category_id uuid NOT NULL,sku text NOT NULL,name text NOT NULL CHECK(length(trim(name))>0),unit text NOT NULL CHECK(length(trim(unit))>0),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,sku),FOREIGN KEY(tenant_id,category_id) REFERENCES asset.category(tenant_id,id)
);
CREATE TABLE asset.stock_location (
 tenant_id uuid NOT NULL,id uuid NOT NULL,branch_id uuid NOT NULL,code text NOT NULL,name text NOT NULL CHECK(length(trim(name))>0),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,branch_id,code),FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id)
);
CREATE TABLE asset.stock_movement (
 tenant_id uuid NOT NULL,id uuid NOT NULL,item_id uuid NOT NULL,location_id uuid NOT NULL,
 kind text NOT NULL CHECK(kind IN ('RECEIPT','ISSUE','ADJUST_IN','ADJUST_OUT')),quantity numeric(19,4) NOT NULL CHECK(quantity>0),
 idempotency_key text NOT NULL CHECK(length(trim(idempotency_key))>0),recorded_by uuid NOT NULL,occurred_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(tenant_id,id),UNIQUE(tenant_id,idempotency_key),
 FOREIGN KEY(tenant_id,item_id) REFERENCES asset.stock_item(tenant_id,id),
 FOREIGN KEY(tenant_id,location_id) REFERENCES asset.stock_location(tenant_id,id),
 FOREIGN KEY(tenant_id,recorded_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE INDEX asset_stock_history ON asset.stock_movement(tenant_id,item_id,location_id,occurred_at);
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['asset.category','asset.equipment','asset.custody','asset.service_contract','asset.maintenance','asset.disposal','asset.stock_item','asset.stock_location','asset.stock_movement']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
