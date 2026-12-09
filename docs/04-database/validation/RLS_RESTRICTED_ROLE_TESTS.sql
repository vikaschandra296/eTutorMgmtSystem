-- Restricted-role integration test. Run only in disposable CI databases.
BEGIN;
CREATE ROLE etutor_rls_probe NOLOGIN NOSUPERUSER NOBYPASSRLS;
GRANT USAGE ON SCHEMA institution TO etutor_rls_probe;
GRANT SELECT, INSERT, UPDATE, DELETE ON institution.branch TO etutor_rls_probe;
INSERT INTO platform.tenant(id,slug,display_name,status) VALUES
('10000000-0000-4000-8000-000000000001','rls-probe-a','Probe A','ACTIVE'),
('10000000-0000-4000-8000-000000000002','rls-probe-b','Probe B','ACTIVE');
INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES
('10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','A','A','ACTIVE'),
('10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000002','B','B','ACTIVE');
SET LOCAL ROLE etutor_rls_probe;
DO $$
BEGIN
 PERFORM set_config('app.tenant_id','',true);
 IF EXISTS(SELECT 1 FROM institution.branch) THEN RAISE EXCEPTION 'DB-T658 missing tenant leaked rows'; END IF;
 RAISE NOTICE 'PASS: DB-T658 missing tenant fails closed';
 PERFORM set_config('app.tenant_id','10000000-0000-4000-8000-000000000001',true);
 IF (SELECT count(*) FROM institution.branch)<>1 OR EXISTS(SELECT 1 FROM institution.branch WHERE code='B') THEN RAISE EXCEPTION 'DB-T659 tenant read isolation failed'; END IF;
 RAISE NOTICE 'PASS: DB-T659 tenant read isolation';
 UPDATE institution.branch SET name='Changed' WHERE code='B';
 IF FOUND THEN RAISE EXCEPTION 'DB-T660 cross tenant update'; END IF;
 RAISE NOTICE 'PASS: DB-T660 cross tenant update blocked';
 DELETE FROM institution.branch WHERE code='B';
 IF FOUND THEN RAISE EXCEPTION 'DB-T661 cross tenant delete'; END IF;
 RAISE NOTICE 'PASS: DB-T661 cross tenant delete blocked';
 BEGIN
 INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES('10000000-0000-4000-8000-000000000002',gen_random_uuid(),'X','X','ACTIVE');
 RAISE EXCEPTION 'DB-T662 cross tenant insert succeeded';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T662 cross tenant insert blocked';
 UPDATE institution.branch SET name='Allowed' WHERE code='A';
 IF NOT FOUND THEN RAISE EXCEPTION 'DB-T663 own update blocked'; END IF;
 RAISE NOTICE 'PASS: DB-T663 own tenant update allowed';
 PERFORM set_config('app.tenant_id','10000000-0000-4000-8000-000000000002',true);
 IF (SELECT count(*) FROM institution.branch)<>1 OR EXISTS(SELECT 1 FROM institution.branch WHERE code='A') THEN RAISE EXCEPTION 'DB-T664 tenant switch failed'; END IF;
 RAISE NOTICE 'PASS: DB-T664 tenant context switch';
END $$;
RESET ROLE;
ROLLBACK;
