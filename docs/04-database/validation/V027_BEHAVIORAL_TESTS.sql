BEGIN;
DO $$
DECLARE
 t uuid := gen_random_uuid();
 b uuid := gen_random_uuid();
 f uuid := gen_random_uuid();
 c uuid := gen_random_uuid();
 a uuid := gen_random_uuid();
 d uuid := gen_random_uuid();
 m uuid := gen_random_uuid();
 v uuid := gen_random_uuid();
 s uuid := gen_random_uuid();
 h uuid := gen_random_uuid();
 y uuid := gen_random_uuid();
 p uuid := gen_random_uuid();
 g uuid := gen_random_uuid();
 actual text;
BEGIN
 INSERT INTO platform.tenant(id,slug,display_name,status) VALUES(t,'test-'||t,'Admission Test','ACTIVE');
 PERFORM set_config('app.tenant_id',t::text,true);
 INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES(t,b,'MAIN','Main','ACTIVE');
 INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES(t,m,'test','reviewer','ACTIVE');
 INSERT INTO academic.academic_year(tenant_id,id,code,starts_on,ends_on,status) VALUES(t,y,'2027','2027-04-01','2028-03-31','ACTIVE');
 INSERT INTO academic.program(tenant_id,id,code,name,kind) VALUES(t,p,'SCHOOL','School','SCHOOL');
 INSERT INTO academic.learning_group(tenant_id,id,branch_id,year_id,program_id,code,capacity) VALUES(t,g,b,y,p,'G1',40);
 INSERT INTO admission.application(tenant_id,id,branch_id,group_id,application_no,applicant_name,status) VALUES(t,a,b,g,'A1','Synthetic Applicant','SUBMITTED');
 actual := '00000';
 BEGIN
  INSERT INTO admission.form_revision VALUES(t,f,b,'ONLINE',1,'{}');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T599 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T599 Form creation';
 actual := '00000';
 BEGIN
  UPDATE admission.form_revision SET definition='[]' WHERE tenant_id=t AND id=f;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T600 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T600 Invalid form definition';
 actual := '00000';
 BEGIN
  INSERT INTO admission.form_revision VALUES(t,gen_random_uuid(),b,'ONLINE',1,'{}');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T601 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T601 Duplicate form revision';
 actual := '00000';
 BEGIN
  INSERT INTO admission.cycle VALUES(t,c,b,f,now(),now()+interval '1 day');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T602 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T602 Cycle creation';
 actual := '00000';
 BEGIN
  UPDATE admission.cycle SET closes_at=opens_at WHERE tenant_id=t AND id=c;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T603 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T603 Invalid cycle dates';
 actual := '00000';
 BEGIN
  INSERT INTO admission.online_submission(tenant_id,application_id,branch_id,cycle_id,answers,idempotency_key) VALUES(t,a,b,c,'{}','SUB1');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T604 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T604 Online submission';
 actual := '00000';
 BEGIN
  UPDATE admission.online_submission SET answers='[]' WHERE tenant_id=t AND application_id=a;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T605 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T605 Invalid answers';
 actual := '00000';
 BEGIN
  INSERT INTO admission.application_document(tenant_id,id,application_id,kind,revision,object_key,sha256,size_bytes) VALUES(t,d,a,'IDENTITY',1,'test/object',repeat('a',64),100);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T606 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T606 Document upload';
 actual := '00000';
 BEGIN
  UPDATE admission.application_document SET sha256='bad' WHERE tenant_id=t AND id=d;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T607 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T607 Invalid hash';
 actual := '00000';
 BEGIN
  UPDATE admission.application_document SET size_bytes=0 WHERE tenant_id=t AND id=d;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T608 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T608 Invalid size';
 actual := '00000';
 BEGIN
  INSERT INTO admission.document_review(tenant_id,id,document_id,reviewer_id,decision) VALUES(t,gen_random_uuid(),d,m,'REJECTED');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T609 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T609 Document rejection requires reason';
 actual := '00000';
 BEGIN
  INSERT INTO admission.document_review(tenant_id,id,document_id,reviewer_id,decision) VALUES(t,v,d,m,'ACCEPTED');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T610 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T610 Document review';
 actual := '00000';
 BEGIN
  INSERT INTO admission.selection_session VALUES(t,s,b,'INTERVIEW',now(),now()+interval '1 hour',10);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T611 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T611 Selection session';
 actual := '00000';
 BEGIN
  UPDATE admission.selection_session SET capacity=0 WHERE tenant_id=t AND id=s;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T612 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T612 Invalid capacity';
 actual := '00000';
 BEGIN
  INSERT INTO admission.selection_booking VALUES(t,s,a,b,'BOOKED',NULL);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T613 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T613 Selection booking';
 actual := '00000';
 BEGIN
  UPDATE admission.selection_booking SET score=101 WHERE tenant_id=t AND session_id=s AND application_id=a;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T614 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T614 Invalid score';
 actual := '00000';
 BEGIN
  INSERT INTO admission.status_history(tenant_id,id,application_id,actor_id,from_status,to_status) VALUES(t,h,a,m,'DRAFT','SUBMITTED');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T615 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T615 Status history';
 actual := '00000';
 BEGIN
  UPDATE admission.status_history SET to_status=from_status WHERE tenant_id=t AND id=h;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T616 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T616 Unchanged status rejected';
 RAISE NOTICE 'SUCCESS: All 18 V027 integrity tests passed';
END $$;
ROLLBACK;
