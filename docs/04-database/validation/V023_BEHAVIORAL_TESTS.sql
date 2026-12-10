BEGIN;
DO $$
DECLARE
 t uuid := gen_random_uuid();
 b uuid := gen_random_uuid();
 j uuid := gen_random_uuid();
 s uuid := gen_random_uuid();
 u uuid := gen_random_uuid();
 p uuid := gen_random_uuid();
 m uuid := gen_random_uuid();
 n uuid := gen_random_uuid();
 q uuid := gen_random_uuid();
 o uuid := gen_random_uuid();
 a uuid := gen_random_uuid();
 h uuid := gen_random_uuid();
 z uuid := gen_random_uuid();
 w uuid := gen_random_uuid();
 c uuid := gen_random_uuid();
 r uuid := gen_random_uuid();
 actual text;
BEGIN
 INSERT INTO platform.tenant(id,slug,display_name,status) VALUES(t,'test-'||t,'Question Test','ACTIVE');
 INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES(t,m,'test','maker','ACTIVE'),(t,n,'test','checker','ACTIVE');
 INSERT INTO academic.subject(tenant_id,id,code,name) VALUES(t,j,'MATH','Math');
 INSERT INTO academic.syllabus(tenant_id,id,subject_id,code,revision,title) VALUES(t,s,j,'S',1,'Syllabus');
 INSERT INTO academic.syllabus_unit(tenant_id,id,syllabus_id,sequence_no,title) VALUES(t,u,s,1,'Unit');
 INSERT INTO academic.syllabus_topic(tenant_id,id,syllabus_id,unit_id,sequence_no,title) VALUES(t,p,s,u,1,'Topic');
 actual := '00000';
 BEGIN
  INSERT INTO examination.question_bank VALUES(t,b,j,s,'BANK','Bank');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T477 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T477 Valid question bank';
 actual := '00000';
 BEGIN
  INSERT INTO examination.question_bank VALUES(t,gen_random_uuid(),j,s,'BANK','Bank');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T478 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T478 Duplicate bank rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.question(tenant_id,id,bank_id,syllabus_id,topic_id,code,revision,body,kind,difficulty,marks,created_by) VALUES(t,q,b,s,p,'Q1',1,'Question','SINGLE_CHOICE','EASY',5,m);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T479 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T479 Valid question';
 actual := '00000';
 BEGIN
  UPDATE examination.question SET marks=0 WHERE id=q AND tenant_id=t;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T480 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T480 Zero marks rejected';
 actual := '00000';
 BEGIN
  UPDATE examination.question SET difficulty='INVALID' WHERE id=q AND tenant_id=t;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T481 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T481 Invalid difficulty rejected';
 actual := '00000';
 BEGIN
  UPDATE examination.question SET kind='INVALID' WHERE id=q AND tenant_id=t;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T482 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T482 Invalid kind rejected';
 actual := '00000';
 BEGIN
  UPDATE examination.question SET revision=0 WHERE id=q AND tenant_id=t;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T483 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T483 Zero revision rejected';
 actual := '00000';
 BEGIN
  UPDATE examination.question SET approved_by=m,status='APPROVED' WHERE id=q AND tenant_id=t;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T484 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T484 Self approval rejected';
 actual := '00000';
 BEGIN
  UPDATE examination.question SET status='APPROVED' WHERE id=q AND tenant_id=t;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T485 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T485 Missing approver rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.question_option VALUES(t,q,o,1,'Option');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T486 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T486 Valid option';
 actual := '00000';
 BEGIN
  INSERT INTO examination.question_option VALUES(t,q,gen_random_uuid(),1,'Other');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T487 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T487 Duplicate option sequence rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.question_answer VALUES(t,a,q,o,NULL);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T488 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T488 Valid answer key';
 actual := '00000';
 BEGIN
  INSERT INTO examination.question_answer VALUES(t,gen_random_uuid(),q,o,NULL);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T489 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T489 Duplicate option answer rejected';
 actual := '00000';
 BEGIN
  UPDATE examination.question_answer SET answer_text='Other' WHERE tenant_id=t AND id=a;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T490 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T490 Ambiguous answer rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.paper_template(tenant_id,id,bank_id,code,revision,title,total_marks,duration_minutes) VALUES(t,h,b,'P',1,'Paper',5,30);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T491 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T491 Valid template';
 actual := '00000';
 BEGIN
  UPDATE examination.paper_template SET duration_minutes=0 WHERE tenant_id=t AND id=h;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T492 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T492 Zero duration rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.paper_template_section(tenant_id,id,template_id,sequence_no,title,question_count,section_marks) VALUES(t,z,h,1,'Section',1,5);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T493 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T493 Valid template section';
 actual := '00000';
 BEGIN
  UPDATE examination.paper_template_section SET question_count=0 WHERE tenant_id=t AND id=z;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T494 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T494 Zero question count rejected';
 actual := '00000';
 BEGIN
  UPDATE examination.paper_template_section SET selection_rules='[]' WHERE tenant_id=t AND id=z;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T495 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T495 Invalid selection rules rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.question_paper(tenant_id,id,template_id,bank_id,code,revision,total_marks,created_by) VALUES(t,w,h,b,'P',1,5,m);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T496 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T496 Valid draft paper';
 actual := '00000';
 BEGIN
  UPDATE examination.question_paper SET total_marks=10 WHERE tenant_id=t AND id=w;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T497 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T497 Incorrect paper marks rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.question_paper_section VALUES(t,c,w,h,b,z,5,1);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T498 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T498 Valid paper section';
 actual := '00000';
 BEGIN
  UPDATE examination.question_paper_section SET section_marks=10 WHERE tenant_id=t AND id=c;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T499 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T499 Incorrect section marks rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.question_paper_item(tenant_id,paper_id,section_id,bank_id,question_id,question_code,marks,sequence_no) VALUES(t,w,c,b,q,'Q1',5,1);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T500 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T500 Unapproved question rejected';
 actual := '00000';
 BEGIN
  UPDATE examination.question SET approved_by=n,status='APPROVED' WHERE tenant_id=t AND id=q;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T501 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T501 Independent question approval';
 actual := '00000';
 BEGIN
  INSERT INTO examination.question_paper_item(tenant_id,paper_id,section_id,bank_id,question_id,question_code,marks,sequence_no) VALUES(t,w,c,b,q,'Q1',5,1);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T502 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T502 Valid paper item';
 actual := '00000';
 BEGIN
  INSERT INTO examination.question_paper_item(tenant_id,paper_id,section_id,bank_id,question_id,question_code,marks,sequence_no) VALUES(t,w,c,b,q,'Q1',5,2);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T503 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T503 Duplicate question rejected';
 actual := '00000';
 BEGIN
  UPDATE examination.question_paper_item SET marks=6 WHERE tenant_id=t AND paper_id=w;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T504 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T504 Incorrect item marks rejected';
 actual := '00000';
 BEGIN
  UPDATE examination.question_paper SET status='PUBLISHED' WHERE tenant_id=t AND id=w;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T505 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T505 Missing publication metadata rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.paper_generation_run(tenant_id,id,paper_id,idempotency_key,method,seed,algorithm_version) VALUES(t,r,w,'RUN1','AUTOMATIC',42,'v1');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T506 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T506 Valid generation run';
 actual := '00000';
 BEGIN
  INSERT INTO examination.paper_generation_run(tenant_id,id,paper_id,idempotency_key,method) VALUES(t,gen_random_uuid(),w,'RUN1','MANUAL');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T507 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T507 Duplicate generation key rejected';
 actual := '00000';
 BEGIN
  UPDATE examination.paper_generation_run SET seed=NULL WHERE tenant_id=t AND id=r;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T508 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T508 Missing automatic seed rejected';
 actual := '00000';
 BEGIN
  UPDATE examination.question_paper SET status='PUBLISHED',approved_by=n,published_at=now() WHERE tenant_id=t AND id=w;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T509 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T509 Valid paper publication';
 IF NOT EXISTS(SELECT 1 FROM examination.question_paper WHERE tenant_id=t AND id=w AND status='PUBLISHED') OR (SELECT count(*) FROM examination.question_paper_item WHERE tenant_id=t AND paper_id=w)<>1 THEN RAISE EXCEPTION 'Final assertion failed'; END IF;
 RAISE NOTICE 'VERIFIED: Published paper and selected question preserved';
 RAISE NOTICE 'SUCCESS: All 33 question bank integrity tests passed';
END $$;
ROLLBACK;
