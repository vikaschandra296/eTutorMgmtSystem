-- Disposable CI-only probe: trigger owner must enforce occupancy for a nonowner,
-- nonlogin, non-bypass role with only scoped enrollment table permissions.
BEGIN;
SELECT set_config('app.tenant_id','a4400000-0000-4000-8000-000000000001',true);
INSERT INTO platform.tenant(id,slug,display_name,status) VALUES
 ('a4400000-0000-4000-8000-000000000001','capacity-restricted-a','Restricted A','ACTIVE'),
 ('a4400000-0000-4000-8000-000000000002','capacity-restricted-b','Restricted B','ACTIVE');
INSERT INTO institution.branch(tenant_id,id,code,name,status)
VALUES ('a4400000-0000-4000-8000-000000000001','a4400000-0000-4000-8000-000000000011','MAIN','Main','ACTIVE');
INSERT INTO academic.academic_year(tenant_id,id,code,starts_on,ends_on,status)
VALUES ('a4400000-0000-4000-8000-000000000001','a4400000-0000-4000-8000-000000000012','Y1','2027-01-01','2027-12-31','ACTIVE');
INSERT INTO academic.program(tenant_id,id,code,name,kind)
VALUES ('a4400000-0000-4000-8000-000000000001','a4400000-0000-4000-8000-000000000013','P1','Program','SCHOOL');
INSERT INTO academic.learning_group(tenant_id,id,branch_id,year_id,program_id,code,capacity)
VALUES ('a4400000-0000-4000-8000-000000000001','a4400000-0000-4000-8000-000000000014',
 'a4400000-0000-4000-8000-000000000011','a4400000-0000-4000-8000-000000000012',
 'a4400000-0000-4000-8000-000000000013','G1',1);
INSERT INTO student.person(tenant_id,id,student_no,legal_name) VALUES
 ('a4400000-0000-4000-8000-000000000001','a4400000-0000-4000-8000-000000000021','S1','Student One'),
 ('a4400000-0000-4000-8000-000000000001','a4400000-0000-4000-8000-000000000022','S2','Student Two');
CREATE ROLE etutor_capacity_runtime_probe NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE;
GRANT USAGE ON SCHEMA student TO etutor_capacity_runtime_probe;
GRANT SELECT,INSERT ON student.enrollment TO etutor_capacity_runtime_probe;
SET LOCAL ROLE etutor_capacity_runtime_probe;
DO $$
DECLARE
 t uuid:='a4400000-0000-4000-8000-000000000001';
 g uuid:='a4400000-0000-4000-8000-000000000014';
BEGIN
 IF current_user<>'etutor_capacity_runtime_probe' OR
    (SELECT rolbypassrls OR rolsuper FROM pg_roles WHERE rolname=current_user) THEN
  RAISE EXCEPTION 'Invalid restricted-role fixture';
 END IF;
 INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,starts_on,status)
 VALUES(t,gen_random_uuid(),'a4400000-0000-4000-8000-000000000021',g,'2027-01-01','ACTIVE');
 BEGIN
  INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,starts_on,status)
  VALUES(t,gen_random_uuid(),'a4400000-0000-4000-8000-000000000022',g,'2027-01-01','ACTIVE');
  RAISE EXCEPTION 'Restricted role bypassed capacity enforcement';
 EXCEPTION WHEN check_violation THEN
  IF SQLERRM<>'Learning group capacity exceeded' THEN RAISE; END IF;
 END;
 IF (SELECT count(*) FROM student.enrollment WHERE tenant_id=t AND group_id=g)<>1 THEN
  RAISE EXCEPTION 'Restricted role occupancy rollback failed';
 END IF;
 IF EXISTS(SELECT 1 FROM student.enrollment
    WHERE tenant_id='a4400000-0000-4000-8000-000000000002') THEN
  RAISE EXCEPTION 'Cross-tenant RLS exposure';
 END IF;
 RAISE NOTICE 'PASS: restricted runtime role enforces capacity, rollback, and RLS isolation';
END $$;
ROLLBACK;
