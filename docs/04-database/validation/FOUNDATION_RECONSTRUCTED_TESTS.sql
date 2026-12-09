-- Reconstructed foundation regression; new IDs, not a claim of recovery of DB-T001-312.
BEGIN;
DO $$
DECLARE
 t uuid := gen_random_uuid();
 b uuid := gen_random_uuid();
 y uuid := gen_random_uuid();
 p uuid := gen_random_uuid();
 g uuid := gen_random_uuid();
 s uuid := gen_random_uuid();
 n uuid := gen_random_uuid();
 e uuid := gen_random_uuid();
 a uuid := gen_random_uuid();
 z uuid := gen_random_uuid();
 k uuid := gen_random_uuid();
 lc uuid := gen_random_uuid();
 lt uuid := gen_random_uuid();
 cp uuid := gen_random_uuid();
 lp uuid := gen_random_uuid();
 lm uuid := gen_random_uuid();
 v uuid := gen_random_uuid();
 rt uuid := gen_random_uuid();
 sp uuid := gen_random_uuid();
 h uuid := gen_random_uuid();
 rm uuid := gen_random_uuid();
 bd uuid := gen_random_uuid();
 ac uuid := gen_random_uuid();
 eq uuid := gen_random_uuid();
 vi uuid := gen_random_uuid();
 vs uuid := gen_random_uuid();
 ev uuid := gen_random_uuid();
 pt uuid := gen_random_uuid();
 cl uuid := gen_random_uuid();
 actual text;
BEGIN
 INSERT INTO platform.tenant(id,slug,display_name,status) VALUES(t,'test-'||t,'Regression','ACTIVE');
 RAISE NOTICE 'PASS: DB-T665 tenant creation';
 PERFORM set_config('app.tenant_id',t::text,true);
 BEGIN
 INSERT INTO platform.tenant(id,slug,display_name,status) VALUES(gen_random_uuid(),'test-'||t,'Duplicate','ACTIVE');
 RAISE EXCEPTION 'Duplicate slug accepted';
 EXCEPTION WHEN unique_violation THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T666 duplicate tenant slug rejected';
 INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES(t,b,'MAIN','Main','ACTIVE');
 RAISE NOTICE 'PASS: DB-T667 branch creation';
 BEGIN
 INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES(t,gen_random_uuid(),'MAIN','Duplicate','ACTIVE');
 RAISE EXCEPTION 'Duplicate branch accepted';
 EXCEPTION WHEN unique_violation THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T668 duplicate branch rejected';
 INSERT INTO academic.academic_year(tenant_id,id,code,starts_on,ends_on,status) VALUES(t,y,'2027','2027-04-01','2028-03-31','ACTIVE');
 INSERT INTO academic.program(tenant_id,id,code,name,kind) VALUES(t,p,'SCHOOL','School','SCHOOL');
 INSERT INTO academic.learning_group(tenant_id,id,branch_id,year_id,program_id,code,capacity) VALUES(t,g,b,y,p,'G1',40);
 RAISE NOTICE 'PASS: DB-T669 academic hierarchy creation';
 BEGIN
 UPDATE academic.learning_group SET capacity=0 WHERE tenant_id=t AND id=g;
 RAISE EXCEPTION 'Zero capacity accepted';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T670 invalid capacity rejected';
 INSERT INTO student.person(tenant_id,id,student_no,legal_name) VALUES(t,s,'S1','Student');
 INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,starts_on,status) VALUES(t,n,s,g,'2027-04-01','ACTIVE');
 RAISE NOTICE 'PASS: DB-T671 enrollment creation';
 BEGIN
 INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,starts_on,status) VALUES(t,gen_random_uuid(),s,g,'2027-04-02','ACTIVE');
 RAISE EXCEPTION 'Duplicate enrollment accepted';
 EXCEPTION WHEN unique_violation THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T672 duplicate active enrollment rejected';
 INSERT INTO admission.application(tenant_id,id,branch_id,group_id,application_no,applicant_name,status) VALUES(t,gen_random_uuid(),b,g,'A1','Applicant','DRAFT');
 RAISE NOTICE 'PASS: DB-T673 admission creation';
 BEGIN
 INSERT INTO admission.application(tenant_id,id,branch_id,group_id,application_no,applicant_name,status) VALUES(t,gen_random_uuid(),b,g,'A1','Duplicate','DRAFT');
 RAISE EXCEPTION 'Duplicate application accepted';
 EXCEPTION WHEN unique_violation THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T674 duplicate application rejected';
 INSERT INTO finance.fee_account(tenant_id,id,enrollment_id,currency) VALUES(t,gen_random_uuid(),n,'INR');
 RAISE NOTICE 'PASS: DB-T675 fee account creation';
 BEGIN
 INSERT INTO finance.fee_account(tenant_id,id,enrollment_id,currency) VALUES(t,gen_random_uuid(),n,'INR');
 RAISE EXCEPTION 'Duplicate fee account accepted';
 EXCEPTION WHEN unique_violation THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T676 duplicate fee account rejected';
 INSERT INTO examination.grading_scheme(tenant_id,id,code,revision,status) VALUES(t,gen_random_uuid(),'GRADE',1,'DRAFT');
 RAISE NOTICE 'PASS: DB-T677 grading scheme creation';
 BEGIN
 INSERT INTO examination.grading_scheme(tenant_id,id,code,revision,status) VALUES(t,gen_random_uuid(),'GRADE',0,'DRAFT');
 RAISE EXCEPTION 'Invalid revision accepted';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T678 invalid grading revision rejected';
END $$;
ROLLBACK;
