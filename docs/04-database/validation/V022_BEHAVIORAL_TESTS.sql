BEGIN;
DO $$
DECLARE
 t uuid := gen_random_uuid();
 b uuid := gen_random_uuid();
 y uuid := gen_random_uuid();
 pr uuid := gen_random_uuid();
 g uuid := gen_random_uuid();
 g2 uuid := gen_random_uuid();
 j uuid := gen_random_uuid();
 e uuid := gen_random_uuid();
 k uuid := gen_random_uuid();
 k2 uuid := gen_random_uuid();
 m uuid := gen_random_uuid();
 st uuid := gen_random_uuid();
 n uuid := gen_random_uuid();
 n2 uuid := gen_random_uuid();
 a uuid := gen_random_uuid();
 f uuid := gen_random_uuid();
 s uuid := gen_random_uuid();
 s2 uuid := gen_random_uuid();
 h uuid := gen_random_uuid();
 v uuid := gen_random_uuid();
 r uuid := gen_random_uuid();
 actual text;
BEGIN
 PERFORM set_config('app.tenant_id',t::text,true);
 INSERT INTO platform.tenant(id,slug,display_name,status) VALUES(t,'test-'||t,'Assignment Test','ACTIVE');
 INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES(t,b,'MAIN','Main','ACTIVE');
 INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES(t,m,'test','teacher','ACTIVE');
 INSERT INTO academic.academic_year(tenant_id,id,code,starts_on,ends_on,status) VALUES(t,y,'2027','2027-04-01','2028-03-31','ACTIVE');
 INSERT INTO academic.program(tenant_id,id,code,name,kind) VALUES(t,pr,'SCHOOL','School','SCHOOL');
 INSERT INTO academic.learning_group(tenant_id,id,branch_id,year_id,program_id,code,capacity) VALUES(t,g,b,y,pr,'G1',40),(t,g2,b,y,pr,'G2',40);
 INSERT INTO academic.subject(tenant_id,id,code,name) VALUES(t,j,'MATH','Math');
 INSERT INTO academic.group_subject(tenant_id,group_id,subject_id) VALUES(t,g,j),(t,g2,j);
 INSERT INTO hr.employee(tenant_id,id,employee_no,legal_name,status) VALUES(t,e,'E1','Teacher','ACTIVE');
 INSERT INTO academic.teacher_assignment(tenant_id,id,employee_id,group_id,subject_id,starts_on) VALUES(t,k,e,g,j,'2027-04-01'),(t,k2,e,g2,j,'2027-04-01');
 INSERT INTO student.person(tenant_id,id,student_no,legal_name) VALUES(t,st,'S1','Student');
 INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,starts_on,status) VALUES(t,n,st,g,'2027-04-01','ACTIVE'),(t,n2,st,g2,'2027-04-01','ACTIVE');
 actual := '00000';
 BEGIN
  INSERT INTO academic.assignment(tenant_id,id,group_id,subject_id,teacher_assignment_id,created_by,code,title,instructions,kind,opens_at,due_at,max_marks) VALUES(t,a,g,j,k,m,'HW1','Homework','Solve problems','HOMEWORK','2027-05-01','2027-05-10',100);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T441 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T441 Valid assignment';
 actual := '00000';
 BEGIN
  INSERT INTO academic.assignment SELECT tenant_id,gen_random_uuid(),group_id,subject_id,teacher_assignment_id,created_by,code,title,instructions,kind,opens_at,due_at,max_marks,allow_late,status,published_at FROM academic.assignment WHERE tenant_id=t AND id=a;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T442 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T442 Duplicate assignment code rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.assignment SET due_at=opens_at WHERE tenant_id=t AND id=a;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T443 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T443 Invalid deadline rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.assignment SET max_marks=0 WHERE tenant_id=t AND id=a;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T444 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T444 Zero maximum marks rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.assignment SET instructions=' ' WHERE tenant_id=t AND id=a;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T445 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T445 Empty instructions rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.assignment SET kind='INVALID' WHERE tenant_id=t AND id=a;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T446 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T446 Invalid kind rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.assignment SET status='PUBLISHED' WHERE tenant_id=t AND id=a;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T447 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T447 Missing publication timestamp rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.assignment SET teacher_assignment_id=k2 WHERE tenant_id=t AND id=a;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T448 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T448 Incorrect teacher mapping rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.assignment SET status='PUBLISHED',published_at='2027-05-01' WHERE tenant_id=t AND id=a;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T449 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T449 Valid publication';
 actual := '00000';
 BEGIN
  INSERT INTO academic.assignment_attachment VALUES(t,f,a,'test/material','material.pdf',100,repeat('a',64));
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T450 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T450 Valid assignment attachment';
 actual := '00000';
 BEGIN
  UPDATE academic.assignment_attachment SET sha256='bad' WHERE tenant_id=t AND id=f;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T451 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T451 Invalid checksum rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.assignment_attachment SET size_bytes=0 WHERE tenant_id=t AND id=f;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T452 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T452 Zero attachment size rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.assignment_recipient(tenant_id,assignment_id,enrollment_id,group_id) VALUES(t,a,n,g);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T453 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T453 Valid recipient';
 actual := '00000';
 BEGIN
  INSERT INTO academic.assignment_recipient(tenant_id,assignment_id,enrollment_id,group_id) VALUES(t,a,n,g);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T454 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T454 Duplicate recipient rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.assignment_recipient(tenant_id,assignment_id,enrollment_id,group_id) VALUES(t,a,n2,g);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T455 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T455 Wrong enrollment group rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.assignment_submission(tenant_id,id,assignment_id,enrollment_id,revision,body,submitted_at,status) VALUES(t,s,a,n,1,'Answer','2027-05-02','SUBMITTED');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T456 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T456 Valid submission';
 actual := '00000';
 BEGIN
  INSERT INTO academic.assignment_submission(tenant_id,id,assignment_id,enrollment_id,revision) VALUES(t,gen_random_uuid(),a,n,1);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T457 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T457 Duplicate submission revision rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.assignment_submission SET revision=0 WHERE tenant_id=t AND id=s;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T458 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T458 Zero revision rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.assignment_submission SET submitted_at=NULL WHERE tenant_id=t AND id=s;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T459 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T459 Missing submission timestamp rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.assignment_submission(tenant_id,id,assignment_id,enrollment_id,revision) VALUES(t,gen_random_uuid(),a,n2,1);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T460 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T460 Unallocated student rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.assignment_submission(tenant_id,id,assignment_id,enrollment_id,revision,body,submitted_at,status) VALUES(t,s2,a,n,2,'Revised','2027-05-03','SUBMITTED');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T461 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T461 Valid resubmission';
 actual := '00000';
 BEGIN
  INSERT INTO academic.submission_attachment VALUES(t,h,s2,'test/answer','answer.pdf',200,repeat('b',64));
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T462 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T462 Valid submission attachment';
 actual := '00000';
 BEGIN
  INSERT INTO academic.submission_attachment VALUES(t,gen_random_uuid(),s2,'test/answer','answer.pdf',200,repeat('b',64));
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T463 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T463 Duplicate submission attachment rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.assignment_evaluation(tenant_id,id,submission_id,assignment_id,evaluator_id,max_marks,marks) VALUES(t,v,s2,a,m,100,80);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T464 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T464 Valid evaluation';
 actual := '00000';
 BEGIN
  UPDATE academic.assignment_evaluation SET marks=101 WHERE tenant_id=t AND id=v;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T465 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T465 Excess marks rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.assignment_evaluation SET marks=-1 WHERE tenant_id=t AND id=v;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T466 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T466 Negative marks rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.assignment_evaluation SET max_marks=200 WHERE tenant_id=t AND id=v;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T467 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T467 Incorrect maximum rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.assignment_evaluation(tenant_id,id,submission_id,assignment_id,evaluator_id,max_marks,marks) VALUES(t,gen_random_uuid(),s2,a,m,100,80);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T468 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T468 Duplicate evaluation rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.assignment_rubric VALUES(t,r,a,1,'Accuracy',100);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T469 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T469 Valid rubric';
 actual := '00000';
 BEGIN
  INSERT INTO academic.assignment_rubric VALUES(t,gen_random_uuid(),a,1,'Other',100);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T470 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T470 Duplicate rubric sequence rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.rubric_score VALUES(t,v,r,a,100,80);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T471 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T471 Valid rubric score';
 actual := '00000';
 BEGIN
  UPDATE academic.rubric_score SET marks=101 WHERE tenant_id=t AND evaluation_id=v AND rubric_id=r;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T472 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T472 Excess rubric score rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.rubric_score SET max_marks=200 WHERE tenant_id=t AND evaluation_id=v AND rubric_id=r;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T473 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T473 Incorrect rubric maximum rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.rubric_score VALUES(t,v,r,a,100,80);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T474 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T474 Duplicate rubric score rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.assignment_evaluation SET status='PUBLISHED' WHERE tenant_id=t AND id=v;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T475 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T475 Missing evaluation publication timestamp rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.assignment_evaluation SET status='PUBLISHED',published_at='2027-05-04' WHERE tenant_id=t AND id=v;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T476 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T476 Valid evaluation publication';
 IF (SELECT count(*) FROM academic.assignment_submission WHERE tenant_id=t AND assignment_id=a)<>2 OR NOT EXISTS(SELECT 1 FROM academic.assignment_evaluation WHERE tenant_id=t AND id=v AND marks=80 AND status='PUBLISHED') OR NOT EXISTS(SELECT 1 FROM academic.rubric_score WHERE tenant_id=t AND evaluation_id=v AND marks=80) THEN RAISE EXCEPTION 'Final integrity assertion failed'; END IF;
 RAISE NOTICE 'VERIFIED: Both submission revisions and published marks preserved';
 RAISE NOTICE 'SUCCESS: All 36 assignment integrity tests passed';
END $$;
ROLLBACK;
