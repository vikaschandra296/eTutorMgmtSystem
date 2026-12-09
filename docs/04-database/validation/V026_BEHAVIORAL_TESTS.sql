BEGIN;
DO $$
DECLARE
 t uuid := gen_random_uuid();
 p uuid := gen_random_uuid();
 s uuid := gen_random_uuid();
 b uuid := gen_random_uuid();
 y uuid := gen_random_uuid();
 a uuid := gen_random_uuid();
 n uuid := gen_random_uuid();
 m uuid := gen_random_uuid();
 q uuid := gen_random_uuid();
 w uuid := gen_random_uuid();
 f uuid := gen_random_uuid();
 d uuid := gen_random_uuid();
 d2 uuid := gen_random_uuid();
 fa uuid := gen_random_uuid();
 fa2 uuid := gen_random_uuid();
 fd uuid := gen_random_uuid();
 br uuid := gen_random_uuid();
 pr uuid := gen_random_uuid();
 g uuid := gen_random_uuid();
 st uuid := gen_random_uuid();
 st2 uuid := gen_random_uuid();
 n2 uuid := gen_random_uuid();
 fh uuid := gen_random_uuid();
 fs uuid := gen_random_uuid();
 fi uuid := gen_random_uuid();
 actual text;
BEGIN
 INSERT INTO platform.tenant(id,slug,display_name,status) VALUES(t,'test-'||t,'Scholarship Test','ACTIVE');
 PERFORM set_config('app.tenant_id',t::text,true);
 INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES(t,br,'MAIN','Main','ACTIVE');
 INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES(t,m,'test','maker','ACTIVE'),(t,q,'test','checker','ACTIVE');
 INSERT INTO academic.academic_year(tenant_id,id,code,starts_on,ends_on,status) VALUES(t,y,'2027','2027-04-01','2028-03-31','ACTIVE');
 INSERT INTO academic.program(tenant_id,id,code,name,kind) VALUES(t,pr,'SCHOOL','School','SCHOOL');
 INSERT INTO academic.learning_group(tenant_id,id,branch_id,year_id,program_id,code,capacity) VALUES(t,g,br,y,pr,'G1',40);
 INSERT INTO student.person(tenant_id,id,student_no,legal_name) VALUES(t,st,'S1','Student'),(t,st2,'S2','Other');
 INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,starts_on,status) VALUES(t,n,st,g,'2027-04-01','ACTIVE'),(t,n2,st2,g,'2027-04-01','ACTIVE');
 INSERT INTO finance.fee_head VALUES(t,fh,'TUITION','Tuition','REVENUE');
 INSERT INTO finance.fee_structure VALUES(t,fs,g,1,'INR','PUBLISHED');
 INSERT INTO finance.installment VALUES(t,fi,fs,fh,'2027-05-01',2000);
 INSERT INTO finance.fee_account VALUES(t,fa,n,'INR'),(t,fa2,n2,'INR');
 INSERT INTO finance.demand VALUES(t,fd,fa,fi,2000,'2027-05-01');
 actual := '00000';
 BEGIN
  INSERT INTO finance.scholarship_provider VALUES(t,p,'GOV','Government','GOVERNMENT');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T572 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T572 Valid provider';
 actual := '00000';
 BEGIN
  INSERT INTO finance.scholarship_provider VALUES(t,gen_random_uuid(),'GOV','Other','PRIVATE');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T573 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T573 Duplicate provider rejected';
 actual := '00000';
 BEGIN
  INSERT INTO finance.scholarship_scheme VALUES(t,s,p,'MERIT',1,'Merit','{}','ACTIVE');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T574 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T574 Valid scheme';
 actual := '00000';
 BEGIN
  UPDATE finance.scholarship_scheme SET eligibility='[]' WHERE tenant_id=t AND id=s;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T575 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T575 Invalid eligibility rejected';
 actual := '00000';
 BEGIN
  INSERT INTO finance.scholarship_budget VALUES(t,b,s,y,'INR',10000);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T576 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T576 Valid budget';
 actual := '00000';
 BEGIN
  UPDATE finance.scholarship_budget SET allocated_amount=0 WHERE tenant_id=t AND id=b;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T577 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T577 Zero budget rejected';
 actual := '00000';
 BEGIN
  INSERT INTO finance.scholarship_application(tenant_id,id,scheme_id,enrollment_id,requested_by) VALUES(t,a,s,n,m);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T578 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T578 Valid application';
 actual := '00000';
 BEGIN
  INSERT INTO finance.scholarship_application(tenant_id,id,scheme_id,enrollment_id,requested_by) VALUES(t,gen_random_uuid(),s,n,m);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T579 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T579 Duplicate application rejected';
 actual := '00000';
 BEGIN
  UPDATE finance.scholarship_application SET reviewed_by=m,status='APPROVED' WHERE tenant_id=t AND id=a;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T580 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T580 Self review rejected';
 actual := '00000';
 BEGIN
  UPDATE finance.scholarship_application SET status='APPROVED' WHERE tenant_id=t AND id=a;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T581 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T581 Missing reviewer rejected';
 actual := '00000';
 BEGIN
  UPDATE finance.scholarship_application SET status='REJECTED',reviewed_by=q WHERE tenant_id=t AND id=a;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T582 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T582 Missing rejection reason rejected';
 actual := '00000';
 BEGIN
  UPDATE finance.scholarship_application SET status='APPROVED',reviewed_by=q WHERE tenant_id=t AND id=a;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T583 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T583 Independent approval';
 actual := '00000';
 BEGIN
  INSERT INTO finance.scholarship_award VALUES(t,w,a,s,n,b,'INR',1000,'ACTIVE');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T584 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T584 Valid award';
 actual := '00000';
 BEGIN
  UPDATE finance.scholarship_award SET currency='USD' WHERE tenant_id=t AND id=w;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T585 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T585 Wrong award currency rejected';
 actual := '00000';
 BEGIN
  INSERT INTO finance.scholarship_award VALUES(t,gen_random_uuid(),a,s,n,b,'INR',1000,'ACTIVE');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T586 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T586 Duplicate award rejected';
 actual := '00000';
 BEGIN
  INSERT INTO finance.scholarship_funding_receipt VALUES(t,f,b,'REF1',5000,now(),m);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T587 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T587 Valid funding receipt';
 actual := '00000';
 BEGIN
  INSERT INTO finance.scholarship_funding_receipt VALUES(t,gen_random_uuid(),b,'REF1',5000,now(),m);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T588 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T588 Duplicate funding reference rejected';
 actual := '00000';
 BEGIN
  UPDATE finance.scholarship_funding_receipt SET amount=-1 WHERE tenant_id=t AND id=f;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T589 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T589 Negative funding rejected';
 actual := '00000';
 BEGIN
  INSERT INTO finance.scholarship_disbursement(tenant_id,id,award_id,enrollment_id,currency,amount,idempotency_key,method) VALUES(t,d,w,n,'INR',500,'D1','FEE_CREDIT');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T590 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T590 Valid fee disbursement';
 actual := '00000';
 BEGIN
  INSERT INTO finance.scholarship_disbursement(tenant_id,id,award_id,enrollment_id,currency,amount,idempotency_key,method) VALUES(t,gen_random_uuid(),w,n,'INR',500,'D1','DIRECT');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T591 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T591 Duplicate idempotency rejected';
 actual := '00000';
 BEGIN
  UPDATE finance.scholarship_disbursement SET status='SETTLED' WHERE tenant_id=t AND id=d;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T592 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T592 Missing settlement time rejected';
 actual := '00000';
 BEGIN
  UPDATE finance.scholarship_disbursement SET status='SETTLED',settled_at=now() WHERE tenant_id=t AND id=d;
  INSERT INTO finance.scholarship_fee_credit(tenant_id,disbursement_id,enrollment_id,currency,account_id,demand_id,amount) VALUES(t,d,n,'INR',fa,fd,500);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T593 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T593 Valid fee credit';
 actual := '00000';
 BEGIN
  UPDATE finance.scholarship_fee_credit SET account_id=fa2 WHERE tenant_id=t AND disbursement_id=d;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T594 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T594 Wrong account rejected';
 actual := '00000';
 BEGIN
  INSERT INTO finance.scholarship_fee_credit(tenant_id,disbursement_id,enrollment_id,currency,account_id,demand_id,amount) VALUES(t,d,n,'INR',fa,fd,500);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T595 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T595 Duplicate fee credit rejected';
 actual := '00000';
 BEGIN
  INSERT INTO finance.scholarship_disbursement(tenant_id,id,award_id,enrollment_id,currency,amount,idempotency_key,method) VALUES(t,d2,w,n,'INR',500,'D2','DIRECT');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T596 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T596 Valid direct disbursement';
 actual := '00000';
 BEGIN
  INSERT INTO finance.scholarship_fee_credit(tenant_id,disbursement_id,enrollment_id,currency,account_id,demand_id,amount) VALUES(t,d2,n,'INR',fa,fd,500);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23503' THEN RAISE EXCEPTION 'FAIL: DB-T597 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T597 Direct disbursement fee credit rejected';
 actual := '00000';
 BEGIN
  UPDATE finance.scholarship_disbursement SET status='SETTLED',settled_at=now() WHERE tenant_id=t AND id=d;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T598 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T598 Valid settlement';
 IF NOT EXISTS(SELECT 1 FROM finance.scholarship_disbursement WHERE tenant_id=t AND id=d AND status='SETTLED') OR NOT EXISTS(SELECT 1 FROM finance.scholarship_fee_credit WHERE tenant_id=t AND disbursement_id=d AND amount=500) THEN RAISE EXCEPTION 'Final assertion failed'; END IF;
 RAISE NOTICE 'SUCCESS: All 27 scholarship integrity tests passed';
END $$;
ROLLBACK;
