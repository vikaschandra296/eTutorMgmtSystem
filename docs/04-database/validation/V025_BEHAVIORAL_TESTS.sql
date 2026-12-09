BEGIN;
DO $$
DECLARE
 t uuid := gen_random_uuid();
 c uuid := gen_random_uuid();
 l uuid := gen_random_uuid();
 r uuid := gen_random_uuid();
 st uuid := gen_random_uuid();
 st2 uuid := gen_random_uuid();
 n uuid := gen_random_uuid();
 m uuid := gen_random_uuid();
 b uuid := gen_random_uuid();
 i uuid := gen_random_uuid();
 h uuid := gen_random_uuid();
 e uuid := gen_random_uuid();
 br uuid := gen_random_uuid();
 y uuid := gen_random_uuid();
 pr uuid := gen_random_uuid();
 g uuid := gen_random_uuid();
 actual text;
BEGIN
 INSERT INTO platform.tenant(id,slug,display_name,status) VALUES(t,'test-'||t,'Certificate Test','ACTIVE');
 PERFORM set_config('app.tenant_id',t::text,true);
 INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES(t,br,'MAIN','Main','ACTIVE');
 INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES(t,m,'test','maker','ACTIVE'),(t,b,'test','checker','ACTIVE');
 INSERT INTO academic.academic_year(tenant_id,id,code,starts_on,ends_on,status) VALUES(t,y,'2026','2026-04-01','2027-03-31','CLOSED');
 INSERT INTO academic.program(tenant_id,id,code,name,kind) VALUES(t,pr,'SCHOOL','School','SCHOOL');
 INSERT INTO academic.learning_group(tenant_id,id,branch_id,year_id,program_id,code,capacity) VALUES(t,g,br,y,pr,'G1',40);
 INSERT INTO student.person(tenant_id,id,student_no,legal_name) VALUES(t,st,'S1','Student'),(t,st2,'S2','Other');
 INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,starts_on,ends_on,status) VALUES(t,n,st,g,'2026-04-01','2027-03-31','COMPLETED');
 actual := '00000';
 BEGIN
  INSERT INTO student.certificate_type(tenant_id,id,code,name) VALUES(t,c,'TC','Transfer');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T544 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T544 Valid certificate type';
 actual := '00000';
 BEGIN
  INSERT INTO student.certificate_type(tenant_id,id,code,name) VALUES(t,gen_random_uuid(),'TC','Other');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T545 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T545 Duplicate type rejected';
 actual := '00000';
 BEGIN
  INSERT INTO student.certificate_template VALUES(t,l,c,1,'{}','APPROVED');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T546 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T546 Valid template';
 actual := '00000';
 BEGIN
  UPDATE student.certificate_template SET layout='[]' WHERE tenant_id=t AND id=l;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T547 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T547 Invalid template layout rejected';
 actual := '00000';
 BEGIN
  INSERT INTO student.certificate_template VALUES(t,gen_random_uuid(),c,1,'{}','DRAFT');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T548 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T548 Duplicate template revision rejected';
 actual := '00000';
 BEGIN
  INSERT INTO student.certificate_request(tenant_id,id,student_id,enrollment_id,type_id,requested_by) VALUES(t,r,st,n,c,m);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T549 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T549 Valid request';
 actual := '00000';
 BEGIN
  UPDATE student.certificate_request SET student_id=st2 WHERE tenant_id=t AND id=r;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T550 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T550 Wrong student rejected';
 actual := '00000';
 BEGIN
  UPDATE student.certificate_request SET approved_by=m,status='APPROVED' WHERE tenant_id=t AND id=r;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T551 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T551 Self approval rejected';
 actual := '00000';
 BEGIN
  UPDATE student.certificate_request SET status='APPROVED' WHERE tenant_id=t AND id=r;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T552 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T552 Missing approver rejected';
 actual := '00000';
 BEGIN
  UPDATE student.certificate_request SET status='REJECTED' WHERE tenant_id=t AND id=r;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T553 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T553 Missing rejection reason rejected';
 actual := '00000';
 BEGIN
  UPDATE student.certificate_request SET approved_by=b,status='APPROVED' WHERE tenant_id=t AND id=r;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T554 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T554 Independent approval accepted';
 actual := '00000';
 BEGIN
  INSERT INTO student.certificate_issue(tenant_id,id,request_id,student_id,type_id,template_id,certificate_no,revision,issued_by,snapshot,verification_hash) VALUES(t,i,r,st,c,l,'TC1',1,b,'{}',repeat('a',64));
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T555 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T555 Valid issuance';
 actual := '00000';
 BEGIN
  UPDATE student.certificate_issue SET verification_hash='bad' WHERE tenant_id=t AND id=i;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T556 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T556 Invalid verification hash rejected';
 actual := '00000';
 BEGIN
  INSERT INTO student.certificate_issue(tenant_id,id,request_id,student_id,type_id,template_id,certificate_no,revision,issued_by,snapshot,verification_hash) VALUES(t,gen_random_uuid(),r,st,c,l,'TC2',2,b,'{}',repeat('b',64));
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T557 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T557 Duplicate current certificate rejected';
 actual := '00000';
 BEGIN
  INSERT INTO student.certificate_revocation(tenant_id,issue_id,requested_by,approved_by,reason) VALUES(t,i,m,m,'Correction');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T558 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T558 Self revocation rejected';
 actual := '00000';
 BEGIN
  INSERT INTO student.certificate_revocation(tenant_id,issue_id,requested_by,approved_by,reason) VALUES(t,i,m,b,' ');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T559 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T559 Blank revocation reason rejected';
 actual := '00000';
 BEGIN
  INSERT INTO student.certificate_revocation(tenant_id,issue_id,requested_by,approved_by,reason) VALUES(t,i,m,b,'Correction');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T560 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T560 Valid revocation record';
 actual := '00000';
 BEGIN
  INSERT INTO student.certificate_revocation(tenant_id,issue_id,requested_by,approved_by,reason) VALUES(t,i,m,b,'Correction');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T561 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T561 Duplicate revocation rejected';
 actual := '00000';
 BEGIN
  UPDATE student.certificate_issue SET status='REVOKED' WHERE tenant_id=t AND id=i;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T562 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T562 Revoked status accepted';
 actual := '00000';
 BEGIN
  INSERT INTO student.alumni_profile(tenant_id,id,student_id,exit_enrollment_id,exit_on,exit_kind) VALUES(t,h,st,n,'2027-03-31','GRADUATED');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T563 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T563 Valid alumni profile';
 actual := '00000';
 BEGIN
  INSERT INTO student.alumni_profile(tenant_id,id,student_id,exit_enrollment_id,exit_on,exit_kind) VALUES(t,gen_random_uuid(),st,n,'2027-03-31','GRADUATED');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T564 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T564 Duplicate alumni exit rejected';
 actual := '00000';
 BEGIN
  UPDATE student.alumni_profile SET contact_opt_in=true WHERE tenant_id=t AND id=h;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T565 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T565 Consent timestamp required';
 actual := '00000';
 BEGIN
  UPDATE student.alumni_profile SET contact_opt_in=true,consented_at=now() WHERE tenant_id=t AND id=h;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T566 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T566 Valid consent accepted';
 actual := '00000';
 BEGIN
  INSERT INTO student.alumni_contact(tenant_id,alumni_id,kind,contact_value) VALUES(t,h,'EMAIL','test@example.invalid');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T567 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T567 Valid contact';
 actual := '00000';
 BEGIN
  INSERT INTO student.alumni_contact(tenant_id,alumni_id,kind,contact_value) VALUES(t,h,'EMAIL','other@example.invalid');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T568 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T568 Duplicate contact kind rejected';
 actual := '00000';
 BEGIN
  UPDATE student.alumni_contact SET contact_value=' ' WHERE tenant_id=t AND alumni_id=h;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T569 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T569 Blank contact rejected';
 actual := '00000';
 BEGIN
  INSERT INTO student.alumni_engagement VALUES(t,e,h,'MENTORING','2027-04-01','Mentoring',m);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T570 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T570 Valid engagement';
 actual := '00000';
 BEGIN
  UPDATE student.alumni_engagement SET kind='INVALID' WHERE tenant_id=t AND id=e;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T571 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T571 Invalid engagement kind rejected';
 IF NOT EXISTS(SELECT 1 FROM student.certificate_issue WHERE tenant_id=t AND id=i AND status='REVOKED') OR NOT EXISTS(SELECT 1 FROM student.alumni_profile WHERE tenant_id=t AND id=h AND student_id=st AND contact_opt_in) THEN RAISE EXCEPTION 'Final assertion failed'; END IF;
 RAISE NOTICE 'SUCCESS: All 28 certificate and alumni integrity tests passed';
END $$;
ROLLBACK;
