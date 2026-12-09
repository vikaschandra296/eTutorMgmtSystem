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
GRANT USAGE ON SCHEMA student, health, finance TO etutor_rls_probe;
GRANT SELECT, INSERT, UPDATE, DELETE ON student.person, health.profile, finance.ledger_account TO etutor_rls_probe;
INSERT INTO student.person(tenant_id,id,student_no,legal_name) VALUES ('10000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001','S1','Synthetic A'),('10000000-0000-4000-8000-000000000002','30000000-0000-4000-8000-000000000002','S1','Synthetic B');
INSERT INTO health.profile(tenant_id,student_id,blood_group) VALUES ('10000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001','O+'),('10000000-0000-4000-8000-000000000002','30000000-0000-4000-8000-000000000002','A+');
INSERT INTO finance.ledger_account VALUES ('10000000-0000-4000-8000-000000000001',gen_random_uuid(),'CASH','Cash A','ASSET','INR'),('10000000-0000-4000-8000-000000000002',gen_random_uuid(),'CASH','Cash B','ASSET','INR');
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
 PERFORM set_config('app.tenant_id','',true);
 IF EXISTS(SELECT 1 FROM student.person) THEN RAISE EXCEPTION 'Missing context leaked student.person'; END IF;
 RAISE NOTICE 'PASS: DB-T732 student.person missing context';
 PERFORM set_config('app.tenant_id','10000000-0000-4000-8000-000000000001',true);
 IF (SELECT count(*) FROM student.person)<>1 OR EXISTS(SELECT 1 FROM student.person WHERE tenant_id<>'10000000-0000-4000-8000-000000000001') THEN RAISE EXCEPTION 'Read isolation failed student.person'; END IF;
 RAISE NOTICE 'PASS: DB-T733 student.person read isolation';
 UPDATE student.person SET tenant_id=tenant_id WHERE tenant_id='10000000-0000-4000-8000-000000000002';
 IF FOUND THEN RAISE EXCEPTION 'Cross tenant update student.person'; END IF;
 RAISE NOTICE 'PASS: DB-T734 student.person update isolation';
 DELETE FROM student.person WHERE tenant_id='10000000-0000-4000-8000-000000000002';
 IF FOUND THEN RAISE EXCEPTION 'Cross tenant delete student.person'; END IF;
 RAISE NOTICE 'PASS: DB-T735 student.person delete isolation';
 PERFORM set_config('app.tenant_id','',true);
 IF EXISTS(SELECT 1 FROM health.profile) THEN RAISE EXCEPTION 'Missing context leaked health.profile'; END IF;
 RAISE NOTICE 'PASS: DB-T736 health.profile missing context';
 PERFORM set_config('app.tenant_id','10000000-0000-4000-8000-000000000001',true);
 IF (SELECT count(*) FROM health.profile)<>1 OR EXISTS(SELECT 1 FROM health.profile WHERE tenant_id<>'10000000-0000-4000-8000-000000000001') THEN RAISE EXCEPTION 'Read isolation failed health.profile'; END IF;
 RAISE NOTICE 'PASS: DB-T737 health.profile read isolation';
 UPDATE health.profile SET tenant_id=tenant_id WHERE tenant_id='10000000-0000-4000-8000-000000000002';
 IF FOUND THEN RAISE EXCEPTION 'Cross tenant update health.profile'; END IF;
 RAISE NOTICE 'PASS: DB-T738 health.profile update isolation';
 DELETE FROM health.profile WHERE tenant_id='10000000-0000-4000-8000-000000000002';
 IF FOUND THEN RAISE EXCEPTION 'Cross tenant delete health.profile'; END IF;
 RAISE NOTICE 'PASS: DB-T739 health.profile delete isolation';
 PERFORM set_config('app.tenant_id','',true);
 IF EXISTS(SELECT 1 FROM finance.ledger_account) THEN RAISE EXCEPTION 'Missing context leaked finance.ledger_account'; END IF;
 RAISE NOTICE 'PASS: DB-T740 finance.ledger_account missing context';
 PERFORM set_config('app.tenant_id','10000000-0000-4000-8000-000000000001',true);
 IF (SELECT count(*) FROM finance.ledger_account)<>1 OR EXISTS(SELECT 1 FROM finance.ledger_account WHERE tenant_id<>'10000000-0000-4000-8000-000000000001') THEN RAISE EXCEPTION 'Read isolation failed finance.ledger_account'; END IF;
 RAISE NOTICE 'PASS: DB-T741 finance.ledger_account read isolation';
 UPDATE finance.ledger_account SET tenant_id=tenant_id WHERE tenant_id='10000000-0000-4000-8000-000000000002';
 IF FOUND THEN RAISE EXCEPTION 'Cross tenant update finance.ledger_account'; END IF;
 RAISE NOTICE 'PASS: DB-T742 finance.ledger_account update isolation';
 DELETE FROM finance.ledger_account WHERE tenant_id='10000000-0000-4000-8000-000000000002';
 IF FOUND THEN RAISE EXCEPTION 'Cross tenant delete finance.ledger_account'; END IF;
 RAISE NOTICE 'PASS: DB-T743 finance.ledger_account delete isolation';
END $$;
RESET ROLE;
ROLLBACK;
