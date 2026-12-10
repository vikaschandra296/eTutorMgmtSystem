BEGIN;
DO $$
DECLARE
 t uuid := gen_random_uuid();
 x uuid := gen_random_uuid();
 s uuid := gen_random_uuid();
 s2 uuid := gen_random_uuid();
 n uuid := gen_random_uuid();
 n2 uuid := gen_random_uuid();
 n3 uuid := gen_random_uuid();
 g uuid := gen_random_uuid();
 g2 uuid := gen_random_uuid();
 m uuid := gen_random_uuid();
 q uuid := gen_random_uuid();
 v uuid := gen_random_uuid();
 b uuid := gen_random_uuid();
 y uuid := gen_random_uuid();
 y2 uuid := gen_random_uuid();
 p uuid := gen_random_uuid();
 actual text;
BEGIN
 INSERT INTO platform.tenant(id,slug,display_name,status) VALUES(t,'test-'||t,'Transition Test','ACTIVE');
 PERFORM set_config('app.tenant_id',t::text,true);
 INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES(t,b,'MAIN','Main','ACTIVE');
 INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES(t,m,'test','maker','ACTIVE'),(t,q,'test','checker','ACTIVE');
 INSERT INTO academic.academic_year(tenant_id,id,code,starts_on,ends_on,status) VALUES(t,y,'2027','2027-04-01','2028-03-31','CLOSED'),(t,y2,'2028','2028-04-01','2029-03-31','ACTIVE');
 INSERT INTO academic.program(tenant_id,id,code,name,kind) VALUES(t,p,'SCHOOL','School','SCHOOL');
 INSERT INTO academic.learning_group(tenant_id,id,branch_id,year_id,program_id,code,capacity) VALUES(t,g,b,y,p,'G1',40),(t,g2,b,y2,p,'G2',40);
 INSERT INTO student.person(tenant_id,id,student_no,legal_name) VALUES(t,s,'S1','Student'),(t,s2,'S2','Other');
 INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,starts_on,ends_on,status) VALUES(t,n,s,g,'2027-04-01','2028-03-31','COMPLETED'),(t,n2,s,g2,'2028-04-01',NULL,'ACTIVE'),(t,n3,s2,g2,'2028-04-01',NULL,'ACTIVE');
 actual := '00000';
 BEGIN
  INSERT INTO student.enrollment_transition(tenant_id,id,student_id,source_enrollment_id,source_group_id,target_group_id,kind,effective_on,requested_by,reason,idempotency_key) VALUES(t,x,s,n,g,g2,'PROMOTION','2028-04-01',m,'Annual promotion','P1');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T617 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T617 Valid transition';
 actual := '00000';
 BEGIN
  UPDATE student.enrollment_transition SET target_group_id=g WHERE tenant_id=t AND id=x;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T618 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T618 Same group rejected';
 actual := '00000';
 BEGIN
  UPDATE student.enrollment_transition SET approved_by=m,status='APPROVED' WHERE tenant_id=t AND id=x;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T619 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T619 Self approval rejected';
 actual := '00000';
 BEGIN
  UPDATE student.enrollment_transition SET status='APPROVED' WHERE tenant_id=t AND id=x;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T620 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T620 Missing approval rejected';
 actual := '00000';
 BEGIN
  UPDATE student.enrollment_transition SET approved_by=q,status='APPROVED' WHERE tenant_id=t AND id=x;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T621 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T621 Independent approval';
 actual := '00000';
 BEGIN
  UPDATE student.enrollment_transition SET status='COMPLETED' WHERE tenant_id=t AND id=x;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T622 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T622 Completion without enrollment rejected';
 actual := '00000';
 BEGIN
  UPDATE student.enrollment_transition SET status='COMPLETED',target_enrollment_id=n3 WHERE tenant_id=t AND id=x;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T623 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T623 Wrong student enrollment rejected';
 actual := '00000';
 BEGIN
  INSERT INTO student.enrollment_transition(tenant_id,id,student_id,source_enrollment_id,source_group_id,target_group_id,kind,effective_on,requested_by,reason,idempotency_key) VALUES(t,gen_random_uuid(),s,n,g,g2,'PROMOTION','2028-04-01',m,'Duplicate','P2');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T624 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T624 Duplicate transition rejected';
 actual := '00000';
 BEGIN
  INSERT INTO student.transition_review(tenant_id,id,transition_id,reviewer_id,decision) VALUES(t,v,x,q,'APPROVED');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T625 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T625 Valid review';
 actual := '00000';
 BEGIN
  INSERT INTO student.transition_review(tenant_id,id,transition_id,reviewer_id,decision) VALUES(t,gen_random_uuid(),x,q,'REJECTED');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T626 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T626 Rejection reason required';
 actual := '00000';
 BEGIN
  UPDATE student.enrollment_transition SET status='COMPLETED',target_enrollment_id=n2 WHERE tenant_id=t AND id=x;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T627 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T627 Valid completion';
 RAISE NOTICE 'SUCCESS: All 11 transition integrity tests passed';
END $$;
ROLLBACK;
