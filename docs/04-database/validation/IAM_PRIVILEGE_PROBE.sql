\set ON_ERROR_STOP on
BEGIN;
CREATE ROLE etutor_iam_probe NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEROLE NOCREATEDB;
GRANT USAGE ON SCHEMA iam TO etutor_iam_probe;
GRANT SELECT ON iam.membership TO etutor_iam_probe;
INSERT INTO platform.tenant(id,slug,display_name,status) VALUES
('a1000000-0000-0000-0000-000000000001','iam-probe-a','Synthetic A','ACTIVE'),
('a1000000-0000-0000-0000-000000000002','iam-probe-b','Synthetic B','ACTIVE');
SELECT set_config('app.tenant_id','a1000000-0000-0000-0000-000000000001',true);
INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES
('a1000000-0000-0000-0000-000000000001','a2000000-0000-0000-0000-000000000001','synthetic','a','ACTIVE');
SELECT set_config('app.tenant_id','a1000000-0000-0000-0000-000000000002',true);
INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES
('a1000000-0000-0000-0000-000000000002','a2000000-0000-0000-0000-000000000002','synthetic','b','ACTIVE');
SET LOCAL ROLE etutor_iam_probe;
SELECT set_config('app.tenant_id','',true);
DO $$ BEGIN
 IF EXISTS (SELECT 1 FROM iam.membership) THEN RAISE EXCEPTION 'missing context leaked membership'; END IF;
 RAISE NOTICE 'PASS: IAM probe missing context';
END $$;
SELECT set_config('app.tenant_id','a1000000-0000-0000-0000-000000000001',true);
DO $$ BEGIN
 IF (SELECT count(*) FROM iam.membership) <> 1 OR EXISTS(SELECT 1 FROM iam.membership WHERE subject <> 'a') THEN RAISE EXCEPTION 'tenant A isolation failed'; END IF;
 IF has_table_privilege(current_user,'iam.membership','UPDATE') OR has_schema_privilege(current_user,'platform','USAGE') OR has_schema_privilege(current_user,'finance','USAGE') THEN RAISE EXCEPTION 'unexpected privilege'; END IF;
 BEGIN
 UPDATE iam.membership SET status='REVOKED';
 RAISE EXCEPTION 'unexpected write success';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 BEGIN
 PERFORM 1 FROM platform.tenant;
 RAISE EXCEPTION 'unexpected registry read success';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 BEGIN
 PERFORM 1 FROM finance.payment;
 RAISE EXCEPTION 'unexpected financial read success';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 RAISE NOTICE 'PASS: IAM probe tenant A and denied writes';
END $$;
SELECT set_config('app.tenant_id','a1000000-0000-0000-0000-000000000002',true);
DO $$ BEGIN
 IF (SELECT count(*) FROM iam.membership) <> 1 OR EXISTS(SELECT 1 FROM iam.membership WHERE subject <> 'b') THEN RAISE EXCEPTION 'tenant B isolation failed'; END IF;
 RAISE NOTICE 'PASS: IAM probe tenant B';
END $$;
RESET ROLE;
ROLLBACK;
