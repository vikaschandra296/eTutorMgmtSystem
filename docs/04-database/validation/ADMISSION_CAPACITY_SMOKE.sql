BEGIN;
SELECT set_config('app.tenant_id','a4200000-0000-4000-8000-000000000001',true);
DO $$
DECLARE t uuid:=current_setting('app.tenant_id')::uuid;
 b uuid:=gen_random_uuid(); y uuid:=gen_random_uuid(); p uuid:=gen_random_uuid(); g uuid:=gen_random_uuid();
 s1 uuid:=gen_random_uuid(); s2 uuid:=gen_random_uuid();
 a uuid:=gen_random_uuid();
 a2 uuid:=gen_random_uuid(); s3 uuid:=gen_random_uuid();
BEGIN
 INSERT INTO platform.tenant(id,slug,display_name,status) VALUES(t,'capacity-smoke','Synthetic','ACTIVE');
 INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES(t,b,'MAIN','Main','ACTIVE');
 INSERT INTO academic.academic_year(tenant_id,id,code,starts_on,ends_on,status) VALUES(t,y,'Y1','2027-01-01','2027-12-31','ACTIVE');
 INSERT INTO academic.program(tenant_id,id,code,name,kind) VALUES(t,p,'P1','Program','SCHOOL');
 INSERT INTO academic.learning_group(tenant_id,id,branch_id,year_id,program_id,code,capacity) VALUES(t,g,b,y,p,'G1',1);
 INSERT INTO student.person(tenant_id,id,student_no,legal_name) VALUES(t,s1,'S1','Synthetic'),(t,s2,'S2','Synthetic');
 INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,starts_on,status) VALUES(t,gen_random_uuid(),s1,g,'2027-01-01','ACTIVE');
 BEGIN
  INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,starts_on,status) VALUES(t,gen_random_uuid(),s2,g,'2027-01-01','ACTIVE');
  RAISE EXCEPTION 'Overbooking unexpectedly succeeded';
 EXCEPTION WHEN check_violation THEN
  IF SQLERRM <> 'Learning group capacity exceeded' THEN RAISE; END IF;
 END;
 IF (SELECT count(*) FROM student.enrollment WHERE tenant_id=t AND group_id=g)<>1 THEN RAISE EXCEPTION 'Invalid final occupancy'; END IF;
 UPDATE academic.learning_group SET capacity=2 WHERE tenant_id=t AND id=g;
 INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,starts_on,status) VALUES(t,gen_random_uuid(),s2,g,'2027-01-01','ACTIVE');
 BEGIN
  UPDATE academic.learning_group SET capacity=1 WHERE tenant_id=t AND id=g;
  RAISE EXCEPTION 'Unsafe capacity reduction succeeded';
 EXCEPTION WHEN check_violation THEN
  IF SQLERRM <> 'Learning group capacity exceeded' THEN RAISE; END IF;
 END;
 IF (SELECT capacity FROM academic.learning_group WHERE tenant_id=t AND id=g)<>2 THEN RAISE EXCEPTION 'Capacity rollback failed'; END IF;
 RAISE NOTICE 'PASS: capacity reduction rejected and rolled back';
 RAISE NOTICE 'PASS: capacity smoke direct enrollment and rollback';
 INSERT INTO admission.application(tenant_id,id,branch_id,group_id,application_no,applicant_name,status)
 VALUES(t,a,b,g,'APP1','Synthetic','APPROVED');
 INSERT INTO admission.seat_reservation(tenant_id,application_id,group_id,status,expires_at)
 VALUES(t,a,g,'HELD',clock_timestamp()-interval '1 hour');
 BEGIN
  UPDATE admission.seat_reservation SET status='COMMITTED' WHERE tenant_id=t AND application_id=a;
  RAISE EXCEPTION 'Expired reservation conversion succeeded';
 EXCEPTION WHEN check_violation THEN
  IF SQLERRM <> 'Reservation is not eligible for conversion' THEN RAISE; END IF;
 END;
 IF (SELECT status FROM admission.seat_reservation WHERE tenant_id=t AND application_id=a)<>'HELD' THEN
  RAISE EXCEPTION 'Expired reservation rollback failed';
 END IF;
 RAISE NOTICE 'PASS: expired reservation conversion rejected and rolled back';
 -- A valid held seat is converted and enrolled in one transaction.
 INSERT INTO student.person(tenant_id,id,student_no,legal_name)
 VALUES(t,s3,'S3','Synthetic');
 INSERT INTO admission.application(tenant_id,id,branch_id,group_id,application_no,applicant_name,status)
 VALUES(t,a2,b,g,'APP2','Synthetic','APPROVED');
 UPDATE academic.learning_group SET capacity=3 WHERE tenant_id=t AND id=g;
 INSERT INTO admission.seat_reservation(tenant_id,application_id,group_id,status,expires_at)
 VALUES(t,a2,g,'HELD',clock_timestamp()+interval '1 hour');
 BEGIN
  INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,application_id,starts_on,status)
  VALUES(t,gen_random_uuid(),s3,g,a2,'2027-01-01','ACTIVE');
  RAISE EXCEPTION 'Uncommitted application enrollment succeeded';
 EXCEPTION WHEN check_violation THEN
  IF SQLERRM <> 'Application enrollment requires committed reservation' THEN RAISE; END IF;
 END;
 BEGIN
  UPDATE admission.seat_reservation SET status='COMMITTED'
  WHERE tenant_id=t AND application_id=a2;
  SET CONSTRAINTS admission.commit_linkage_guard IMMEDIATE;
  RAISE EXCEPTION 'Orphan committed reservation unexpectedly validated';
 EXCEPTION WHEN check_violation THEN
  IF SQLERRM <> 'Committed reservation requires active application enrollment' THEN RAISE; END IF;
 END;
 IF (SELECT status FROM admission.seat_reservation WHERE tenant_id=t AND application_id=a2)<>'HELD' THEN
  RAISE EXCEPTION 'Orphan conversion did not roll back';
 END IF;
 RAISE NOTICE 'PASS: orphan committed reservation rejected and rolled back';
 UPDATE admission.seat_reservation SET status='COMMITTED'
 WHERE tenant_id=t AND application_id=a2;
 INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,application_id,starts_on,status)
 VALUES(t,gen_random_uuid(),s3,g,a2,'2027-01-01','ACTIVE');
 SET CONSTRAINTS admission.commit_linkage_guard IMMEDIATE;
 IF (SELECT count(*) FROM student.enrollment WHERE tenant_id=t AND group_id=g AND status='ACTIVE')<>3 THEN
  RAISE EXCEPTION 'Committed seat conversion lost capacity invariant';
 END IF;
 RAISE NOTICE 'PASS: committed reservation converts to application enrollment';
END $$;
ROLLBACK;
