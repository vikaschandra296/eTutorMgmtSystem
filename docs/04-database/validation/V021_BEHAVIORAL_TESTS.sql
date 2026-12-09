BEGIN;
DO $$
DECLARE
 t uuid := gen_random_uuid();
 b uuid := gen_random_uuid();
 y uuid := gen_random_uuid();
 pr uuid := gen_random_uuid();
 g uuid := gen_random_uuid();
 j uuid := gen_random_uuid();
 j2 uuid := gen_random_uuid();
 e uuid := gen_random_uuid();
 k uuid := gen_random_uuid();
 k2 uuid := gen_random_uuid();
 m uuid := gen_random_uuid();
 c uuid := gen_random_uuid();
 s uuid := gen_random_uuid();
 s2 uuid := gen_random_uuid();
 u uuid := gen_random_uuid();
 u2 uuid := gen_random_uuid();
 q uuid := gen_random_uuid();
 q2 uuid := gen_random_uuid();
 a uuid := gen_random_uuid();
 p uuid := gen_random_uuid();
 v uuid := gen_random_uuid();
 l uuid := gen_random_uuid();
 actual text;
BEGIN
 INSERT INTO platform.tenant(id,slug,display_name,status) VALUES(t,'test-'||t,'Lesson Test','ACTIVE');
 INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES(t,b,'MAIN','Main','ACTIVE');
 INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES(t,m,'test','maker','ACTIVE'),(t,c,'test','checker','ACTIVE');
 INSERT INTO academic.academic_year(tenant_id,id,code,starts_on,ends_on,status) VALUES(t,y,'2027','2027-04-01','2028-03-31','ACTIVE');
 INSERT INTO academic.program(tenant_id,id,code,name,kind) VALUES(t,pr,'SCHOOL','School','SCHOOL');
 INSERT INTO academic.learning_group(tenant_id,id,branch_id,year_id,program_id,code,capacity) VALUES(t,g,b,y,pr,'G1',40);
 INSERT INTO academic.subject(tenant_id,id,code,name) VALUES(t,j,'MATH','Math'),(t,j2,'SCI','Science');
 INSERT INTO academic.group_subject(tenant_id,group_id,subject_id) VALUES(t,g,j),(t,g,j2);
 INSERT INTO hr.employee(tenant_id,id,employee_no,legal_name,status) VALUES(t,e,'E1','Teacher','ACTIVE');
 INSERT INTO academic.teacher_assignment(tenant_id,id,employee_id,group_id,subject_id,starts_on) VALUES(t,k,e,g,j,'2027-04-01'),(t,k2,e,g,j2,'2027-04-01');
 INSERT INTO academic.syllabus(tenant_id,id,subject_id,code,revision,title) VALUES(t,s2,j,'OTHER',1,'Other');
 INSERT INTO academic.syllabus_unit VALUES(t,u2,s2,1,'Other');
 INSERT INTO academic.syllabus_topic VALUES(t,q2,s2,u2,1,'Other');
 actual := '00000';
 BEGIN
  INSERT INTO academic.syllabus(tenant_id,id,subject_id,code,revision,title) VALUES(t,s,j,'MATH',1,'Math');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T411 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T411 Valid syllabus';
 actual := '00000';
 BEGIN
  INSERT INTO academic.syllabus(tenant_id,id,subject_id,code,revision,title) VALUES(t,gen_random_uuid(),j,'MATH',1,'Math');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T412 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T412 Duplicate revision rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.syllabus SET revision=0 WHERE tenant_id=t AND id=s;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T413 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T413 Zero revision rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.syllabus SET status='INVALID' WHERE tenant_id=t AND id=s;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T414 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T414 Invalid status rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.syllabus_unit VALUES(t,u,s,1,'Numbers');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T415 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T415 Valid unit';
 actual := '00000';
 BEGIN
  INSERT INTO academic.syllabus_unit VALUES(t,gen_random_uuid(),s,1,'Other');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T416 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T416 Duplicate unit sequence rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.syllabus_unit SET sequence_no=0 WHERE tenant_id=t AND id=u;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T417 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T417 Zero unit sequence rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.syllabus_topic VALUES(t,q,s,u,1,'Addition');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T418 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T418 Valid topic';
 actual := '00000';
 BEGIN
  INSERT INTO academic.syllabus_topic VALUES(t,gen_random_uuid(),s,u,1,'Other');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T419 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T419 Duplicate topic sequence rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.syllabus_topic VALUES(t,gen_random_uuid(),s2,u,2,'Other');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T420 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T420 Cross-syllabus unit rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.syllabus_assignment VALUES(t,a,s,g,j);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T421 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T421 Valid syllabus assignment';
 actual := '00000';
 BEGIN
  INSERT INTO academic.syllabus_assignment VALUES(t,gen_random_uuid(),s,g,j);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T422 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T422 Duplicate assignment rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.syllabus_assignment VALUES(t,gen_random_uuid(),s,g,j2);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T423 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T423 Incorrect subject mapping rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.lesson_plan(tenant_id,id,assignment_id,syllabus_id,group_id,subject_id,teacher_assignment_id,planned_on,planned_minutes,title,objectives,created_by) VALUES(t,p,a,s,g,j,k,'2027-05-01',45,'Addition','Add numbers',m);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T424 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T424 Valid lesson plan';
 actual := '00000';
 BEGIN
  UPDATE academic.lesson_plan SET planned_minutes=0 WHERE tenant_id=t AND id=p;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T425 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T425 Zero planned duration rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.lesson_plan SET objectives=' ' WHERE tenant_id=t AND id=p;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T426 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T426 Empty objectives rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.lesson_plan SET teacher_assignment_id=k2 WHERE tenant_id=t AND id=p;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T427 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T427 Incorrect teacher assignment rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.lesson_plan_topic VALUES(t,p,s,q);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T428 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T428 Valid planned topic';
 actual := '00000';
 BEGIN
  INSERT INTO academic.lesson_plan_topic VALUES(t,p,s,q);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T429 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T429 Duplicate planned topic rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.lesson_plan_topic VALUES(t,p,s,q2);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T430 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T430 Cross-syllabus topic rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.lesson_review(tenant_id,id,plan_id,created_by,reviewer_id,decision) VALUES(t,v,p,m,c,'APPROVED');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T431 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T431 Valid independent review';
 actual := '00000';
 BEGIN
  UPDATE academic.lesson_review SET reviewer_id=m WHERE tenant_id=t AND id=v;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T432 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T432 Self-review rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.lesson_review SET decision='REJECTED' WHERE tenant_id=t AND id=v;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T433 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T433 Missing rejection reason rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.lesson_review SET created_by=c,reviewer_id=m WHERE tenant_id=t AND id=v;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T434 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T434 Incorrect creator rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.lesson_delivery(tenant_id,id,plan_id,topic_id,delivered_on,actual_minutes,coverage_percent) VALUES(t,l,p,q,'2027-05-01',40,80);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T435 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T435 Valid lesson delivery';
 actual := '00000';
 BEGIN
  UPDATE academic.lesson_delivery SET coverage_percent=101 WHERE tenant_id=t AND id=l;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T436 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T436 Excess coverage rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.lesson_delivery SET actual_minutes=0 WHERE tenant_id=t AND id=l;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T437 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T437 Zero actual duration rejected';
 actual := '00000';
 BEGIN
  UPDATE academic.lesson_delivery SET topic_id=q2 WHERE tenant_id=t AND id=l;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T438 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T438 Unplanned topic delivery rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.lesson_delivery(tenant_id,id,plan_id,topic_id,delivered_on,actual_minutes,coverage_percent) VALUES(t,gen_random_uuid(),p,q,'2027-05-01',40,80);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T439 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T439 Duplicate daily delivery rejected';
 actual := '00000';
 BEGIN
  INSERT INTO academic.lesson_delivery(tenant_id,id,plan_id,topic_id,delivered_on,actual_minutes,coverage_percent) VALUES(t,gen_random_uuid(),p,q,'2027-05-02',10,20);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T440 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T440 Valid subsequent delivery';
 IF NOT EXISTS(SELECT 1 FROM academic.lesson_review WHERE tenant_id=t AND id=v AND decision='APPROVED' AND reviewer_id=c) OR (SELECT count(*) FROM academic.lesson_delivery WHERE tenant_id=t AND plan_id=p)<>2 THEN RAISE EXCEPTION 'Final integrity assertion failed'; END IF;
 RAISE NOTICE 'SUCCESS: All 30 syllabus and lesson planning integrity tests passed';
END $$;
ROLLBACK;
