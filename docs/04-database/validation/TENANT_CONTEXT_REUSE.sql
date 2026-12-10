\set ON_ERROR_STOP on
BEGIN;
CREATE ROLE etutor_context_probe NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEROLE NOCREATEDB;
GRANT USAGE ON SCHEMA iam TO etutor_context_probe;
GRANT SELECT ON iam.membership TO etutor_context_probe;
INSERT INTO platform.tenant(id,slug,display_name,status) VALUES
('a4100000-0000-4000-8000-000000000001','context-probe-a','Synthetic A','ACTIVE'),
('a4100000-0000-4000-8000-000000000002','context-probe-b','Synthetic B','ACTIVE');
SELECT set_config('app.tenant_id','a4100000-0000-4000-8000-000000000001',true);
INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES
('a4100000-0000-4000-8000-000000000001',gen_random_uuid(),'synthetic','a','ACTIVE');
SELECT set_config('app.tenant_id','a4100000-0000-4000-8000-000000000002',true);
INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES
('a4100000-0000-4000-8000-000000000002',gen_random_uuid(),'synthetic','b','ACTIVE');
COMMIT;
SET ROLE etutor_context_probe;
BEGIN;
SELECT set_config('app.tenant_id','a4100000-0000-4000-8000-000000000001',true);
DO $$ BEGIN IF (SELECT count(*) FROM iam.membership)<>1 OR EXISTS(SELECT 1 FROM iam.membership WHERE subject<>'a') THEN RAISE EXCEPTION 'A isolation failed'; END IF; END $$;
COMMIT;
BEGIN;
DO $$ BEGIN IF EXISTS(SELECT 1 FROM iam.membership) THEN RAISE EXCEPTION 'Context leaked after commit'; END IF; END $$;
SELECT set_config('app.tenant_id','a4100000-0000-4000-8000-000000000002',true);
DO $$ BEGIN IF (SELECT count(*) FROM iam.membership)<>1 OR EXISTS(SELECT 1 FROM iam.membership WHERE subject<>'b') THEN RAISE EXCEPTION 'B isolation failed'; END IF; END $$;
ROLLBACK;
BEGIN;
DO $$ BEGIN IF EXISTS(SELECT 1 FROM iam.membership) THEN RAISE EXCEPTION 'Context leaked after rollback'; END IF; END $$;
COMMIT;
RESET ROLE;
\echo PASS: reused session context cleared after commit and rollback
