BEGIN;
DO $$
DECLARE
 t uuid := gen_random_uuid();
 p uuid := gen_random_uuid();
 y uuid := gen_random_uuid();
 c uuid := gen_random_uuid();
 s uuid := gen_random_uuid();
 g uuid := gen_random_uuid();
 g2 uuid := gen_random_uuid();
 gs uuid := gen_random_uuid();
 k uuid := gen_random_uuid();
 a uuid := gen_random_uuid();
 j uuid := gen_random_uuid();
 h uuid := gen_random_uuid();
 l uuid := gen_random_uuid();
 r uuid := gen_random_uuid();
 n uuid := gen_random_uuid();
 n2 uuid := gen_random_uuid();
 m uuid := gen_random_uuid();
 b uuid := gen_random_uuid();
 z uuid := gen_random_uuid();
 v uuid := gen_random_uuid();
 br uuid := gen_random_uuid();
 pr uuid := gen_random_uuid();
 st uuid := gen_random_uuid();
 actual text;
BEGIN
 PERFORM set_config('app.tenant_id',t::text,true);
 INSERT INTO platform.tenant(id,slug,display_name,status) VALUES(t,'test-'||t,'Report Card Test','ACTIVE');
 INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES(t,br,'MAIN','Main','ACTIVE');
 INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES(t,m,'test','maker','ACTIVE'),(t,b,'test','checker','ACTIVE');
 INSERT INTO academic.academic_year(tenant_id,id,code,starts_on,ends_on,status) VALUES(t,y,'2027','2027-04-01','2028-03-31','ACTIVE');
 INSERT INTO academic.program(tenant_id,id,code,name,kind) VALUES(t,pr,'SCHOOL','School','SCHOOL');
 INSERT INTO academic.learning_group(tenant_id,id,branch_id,year_id,program_id,code,capacity) VALUES(t,g,br,y,pr,'G1',40),(t,g2,br,y,pr,'G2',40);
 INSERT INTO academic.subject(tenant_id,id,code,name) VALUES(t,j,'MATH','Math');
 INSERT INTO academic.group_subject(tenant_id,group_id,subject_id) VALUES(t,g,j);
 INSERT INTO student.person(tenant_id,id,student_no,legal_name) VALUES(t,st,'S1','Student');
 INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,starts_on,status) VALUES(t,n,st,g,'2027-04-01','ACTIVE'),(t,n2,st,g2,'2027-04-01','ACTIVE');
 INSERT INTO examination.grading_scheme VALUES(t,gs,'STANDARD',1,'APPROVED');
 INSERT INTO examination.assessment VALUES(t,a,g,j,'Test',100,'CLOSED');
 actual := '00000';
 BEGIN
  INSERT INTO examination.assessment_period VALUES(t,p,y,'TERM1','2027-04-01','2027-09-30');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T510 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T510 Valid period';
 actual := '00000';
 BEGIN
  UPDATE examination.assessment_period SET ends_on='2027-03-01' WHERE tenant_id=t AND id=p;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T511 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T511 Invalid period dates rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.assessment_period VALUES(t,gen_random_uuid(),y,'TERM1','2027-04-01','2027-09-30');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T512 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T512 Duplicate period rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.assessment_category VALUES(t,c,'FA','Formative');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T513 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T513 Valid category';
 actual := '00000';
 BEGIN
  INSERT INTO examination.assessment_category VALUES(t,gen_random_uuid(),'FA','Other');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T514 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T514 Duplicate category rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.evaluation_scheme VALUES(t,s,g,p,gs,1,'DRAFT');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T515 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T515 Valid evaluation scheme';
 actual := '00000';
 BEGIN
  UPDATE examination.evaluation_scheme SET revision=0 WHERE tenant_id=t AND id=s;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T516 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T516 Zero revision rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.evaluation_scheme VALUES(t,gen_random_uuid(),g,p,gs,1,'DRAFT');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T517 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T517 Duplicate scheme revision rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.evaluation_component VALUES(t,k,s,c,100);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T518 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T518 Valid component';
 actual := '00000';
 BEGIN
  UPDATE examination.evaluation_component SET weight_pct=101 WHERE tenant_id=t AND id=k;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T519 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T519 Excess weight rejected';
 actual := '00000';
 BEGIN
  UPDATE examination.evaluation_component SET weight_pct=0 WHERE tenant_id=t AND id=k;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T520 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T520 Zero weight rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.component_assessment VALUES(t,s,k,a,g,j);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T521 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T521 Valid assessment mapping';
 actual := '00000';
 BEGIN
  INSERT INTO examination.component_assessment VALUES(t,s,k,a,g,j);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T522 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T522 Duplicate assessment mapping rejected';
 actual := '00000';
 BEGIN
  UPDATE examination.component_assessment SET subject_id=gen_random_uuid() WHERE tenant_id=t AND scheme_id=s;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T523 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T523 Wrong assessment subject rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.co_scholastic_activity VALUES(t,h,s,'ART','Art',ARRAY['A','B']);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T524 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T524 Valid activity';
 actual := '00000';
 BEGIN
  UPDATE examination.co_scholastic_activity SET allowed_grades=ARRAY[]::text[] WHERE tenant_id=t AND id=h;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T525 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T525 Empty grade list rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.report_card_template VALUES(t,l,'STANDARD',1,'{}');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T526 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T526 Valid report template';
 actual := '00000';
 BEGIN
  UPDATE examination.report_card_template SET layout='[]' WHERE tenant_id=t AND id=l;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T527 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T527 Invalid layout rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.report_card(tenant_id,id,scheme_id,group_id,enrollment_id,template_id,revision,created_by) VALUES(t,r,s,g,n,l,1,m);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T528 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T528 Valid draft card';
 actual := '00000';
 BEGIN
  INSERT INTO examination.report_card(tenant_id,id,scheme_id,group_id,enrollment_id,template_id,revision,created_by) VALUES(t,gen_random_uuid(),s,g,n,l,1,m);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T529 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T529 Duplicate card revision rejected';
 actual := '00000';
 BEGIN
  UPDATE examination.report_card SET enrollment_id=n2 WHERE tenant_id=t AND id=r;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T530 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T530 Wrong enrollment group rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.co_scholastic_grade VALUES(t,r,s,h,'A',m);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T531 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T531 Valid activity grade';
 actual := '00000';
 BEGIN
  INSERT INTO examination.co_scholastic_grade VALUES(t,r,s,h,'B',m);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T532 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T532 Duplicate activity grade rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.report_card_subject VALUES(t,r,g,j,85,'A');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T533 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T533 Valid subject result';
 actual := '00000';
 BEGIN
  UPDATE examination.report_card_subject SET percentage=101 WHERE tenant_id=t AND card_id=r;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T534 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T534 Excess percentage rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.report_card_remark VALUES(t,z,r,m,'TEACHER','Good progress');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T535 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T535 Valid remark';
 actual := '00000';
 BEGIN
  UPDATE examination.report_card_remark SET body=' ' WHERE tenant_id=t AND id=z;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T536 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T536 Empty remark rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.report_card_review(tenant_id,id,card_id,creator_id,reviewer_id,decision) VALUES(t,gen_random_uuid(),r,m,m,'APPROVED');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T537 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T537 Self review rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.report_card_review(tenant_id,id,card_id,creator_id,reviewer_id,decision) VALUES(t,gen_random_uuid(),r,m,b,'REJECTED');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T538 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T538 Missing rejection reason rejected';
 actual := '00000';
 BEGIN
  INSERT INTO examination.report_card_review(tenant_id,id,card_id,creator_id,reviewer_id,decision) VALUES(t,v,r,m,b,'APPROVED');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T539 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T539 Independent review accepted';
 actual := '00000';
 BEGIN
  UPDATE examination.report_card SET status='PUBLISHED' WHERE tenant_id=t AND id=r;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T540 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T540 Missing publication metadata rejected';
 actual := '00000';
 BEGIN
  UPDATE examination.report_card SET status='PUBLISHED',approved_by=m,published_at=now() WHERE tenant_id=t AND id=r;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T541 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T541 Self approval rejected';
 actual := '00000';
 BEGIN
  UPDATE examination.report_card SET status='PUBLISHED',approved_by=b,published_at=now() WHERE tenant_id=t AND id=r;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T542 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T542 Valid publication';
 actual := '00000';
 BEGIN
  INSERT INTO examination.report_card(tenant_id,id,scheme_id,group_id,enrollment_id,template_id,revision,created_by,approved_by,status,published_at) VALUES(t,gen_random_uuid(),s,g,n,l,2,m,b,'PUBLISHED',now());
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T543 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T543 Duplicate current card rejected';
 IF NOT EXISTS(SELECT 1 FROM examination.report_card WHERE tenant_id=t AND id=r AND status='PUBLISHED' AND approved_by=b) OR NOT EXISTS(SELECT 1 FROM examination.report_card_subject WHERE tenant_id=t AND card_id=r AND percentage=85) OR NOT EXISTS(SELECT 1 FROM examination.co_scholastic_grade WHERE tenant_id=t AND card_id=r AND grade='A') THEN RAISE EXCEPTION 'Final integrity assertion failed'; END IF;
 RAISE NOTICE 'VERIFIED: Published card, subject result and activity grade preserved';
 RAISE NOTICE 'SUCCESS: All 34 report card integrity tests passed';
END $$;
ROLLBACK;
