-- V030: portal identity relationships.
CREATE TABLE iam.student_portal_link (
 tenant_id uuid NOT NULL,membership_id uuid NOT NULL,student_id uuid NOT NULL,verified_at timestamptz NOT NULL,revoked_at timestamptz,
 CHECK(revoked_at IS NULL OR revoked_at>=verified_at),PRIMARY KEY(tenant_id,membership_id,student_id),
 FOREIGN KEY(tenant_id,membership_id) REFERENCES iam.membership(tenant_id,id),FOREIGN KEY(tenant_id,student_id) REFERENCES student.person(tenant_id,id)
);
CREATE UNIQUE INDEX student_portal_active_member ON iam.student_portal_link(tenant_id,membership_id) WHERE revoked_at IS NULL;
CREATE UNIQUE INDEX student_portal_active_student ON iam.student_portal_link(tenant_id,student_id) WHERE revoked_at IS NULL;
CREATE TABLE iam.guardian_portal_link (
 tenant_id uuid NOT NULL,membership_id uuid NOT NULL,guardian_id uuid NOT NULL,verified_at timestamptz NOT NULL,revoked_at timestamptz,
 CHECK(revoked_at IS NULL OR revoked_at>=verified_at),PRIMARY KEY(tenant_id,membership_id,guardian_id),
 FOREIGN KEY(tenant_id,membership_id) REFERENCES iam.membership(tenant_id,id),FOREIGN KEY(tenant_id,guardian_id) REFERENCES student.guardian(tenant_id,id)
);
CREATE UNIQUE INDEX guardian_portal_active_member ON iam.guardian_portal_link(tenant_id,membership_id) WHERE revoked_at IS NULL;
CREATE UNIQUE INDEX guardian_portal_active_guardian ON iam.guardian_portal_link(tenant_id,guardian_id) WHERE revoked_at IS NULL;
CREATE TABLE iam.portal_consent (
 tenant_id uuid NOT NULL,id uuid NOT NULL,membership_id uuid NOT NULL,purpose text NOT NULL CHECK(trim(purpose)<>''),policy_revision text NOT NULL CHECK(trim(policy_revision)<>''),granted_at timestamptz NOT NULL,withdrawn_at timestamptz,
 CHECK(withdrawn_at IS NULL OR withdrawn_at>=granted_at),PRIMARY KEY(tenant_id,id),FOREIGN KEY(tenant_id,membership_id) REFERENCES iam.membership(tenant_id,id)
);
CREATE UNIQUE INDEX portal_consent_current ON iam.portal_consent(tenant_id,membership_id,purpose) WHERE withdrawn_at IS NULL;
DO $$ DECLARE t regclass; BEGIN
 FOREACH t IN ARRAY ARRAY['iam.student_portal_link','iam.guardian_portal_link','iam.portal_consent']::regclass[] LOOP
 EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE %s FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('CREATE POLICY tenant_scope ON %s USING (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid) WITH CHECK (tenant_id = nullif(current_setting(''app.tenant_id'',true),'''')::uuid)',t);
 END LOOP;
END $$;
