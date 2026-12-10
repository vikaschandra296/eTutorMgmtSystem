BEGIN;
-- Disposable probe grants only; not the production runtime role.
CREATE ROLE etutor_finance_probe NOLOGIN NOSUPERUSER NOBYPASSRLS;
GRANT USAGE ON SCHEMA finance TO etutor_finance_probe;
GRANT SELECT ON finance.payment,finance.demand,finance.allocation,finance.refund_request,finance.scholarship_disbursement,finance.scholarship_fee_credit TO etutor_finance_probe;
GRANT INSERT,UPDATE ON finance.allocation TO etutor_finance_probe;
GRANT SELECT,INSERT,UPDATE ON finance.transaction_guard TO etutor_finance_probe;
GRANT EXECUTE ON FUNCTION finance.validate_financial_totals(uuid) TO etutor_finance_probe;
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
 pay uuid := gen_random_uuid();
 pay2 uuid := gen_random_uuid();
 refund uuid := gen_random_uuid();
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
 INSERT INTO finance.payment(tenant_id,id,account_id,currency,amount,idempotency_key,provider,provider_account,status) VALUES(t,pay,fa,'INR',1000,'P1','TEST','A','SETTLED'),(t,pay2,fa,'INR',2000,'P2','TEST','A','PENDING');
 actual := '00000';
 BEGIN
  INSERT INTO finance.allocation VALUES(t,pay,fd,fa,800);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T762 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T762 Valid allocation';
 actual := '00000';
 BEGIN
  UPDATE finance.allocation SET amount=1001 WHERE tenant_id=t AND payment_id=pay;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T763 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T763 Payment overflow';
 actual := '00000';
 BEGIN
  INSERT INTO finance.allocation VALUES(t,pay2,fd,fa,100);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T764 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T764 Pending payment rejected';
 actual := '00000';
 BEGIN
  UPDATE finance.payment SET amount=799 WHERE tenant_id=t AND id=pay;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T765 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T765 Payment reduction rejected';
 actual := '00000';
 BEGIN
  UPDATE finance.payment SET status='FAILED' WHERE tenant_id=t AND id=pay;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T766 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T766 Invalid status change rejected';
 actual := '00000';
 BEGIN
  INSERT INTO finance.refund_request(tenant_id,id,payment_id,amount,requested_by,status) VALUES(t,refund,pay,200,m,'REQUESTED');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T767 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T767 Exact remaining refund';
 actual := '00000';
 BEGIN
  UPDATE finance.refund_request SET amount=201 WHERE tenant_id=t AND id=refund;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T768 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T768 Refund overflow';
 actual := '00000';
 BEGIN
  UPDATE finance.allocation SET amount=801 WHERE tenant_id=t AND payment_id=pay;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T769 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T769 Combined limit';
 actual := '00000';
 BEGIN
  UPDATE finance.refund_request SET status='REJECTED' WHERE tenant_id=t AND id=refund;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T770 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T770 Release reservation';
 actual := '00000';
 BEGIN
  UPDATE finance.allocation SET amount=1000 WHERE tenant_id=t AND payment_id=pay;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T771 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T771 Exact payment limit';
 actual := '00000';
 BEGIN
  UPDATE finance.payment SET status='SETTLED' WHERE tenant_id=t AND id=pay2;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T772 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T772 Settle second payment';
 actual := '00000';
 BEGIN
  INSERT INTO finance.allocation VALUES(t,pay2,fd,fa,1001);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T773 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T773 Demand overflow';
 actual := '00000';
 BEGIN
  INSERT INTO finance.allocation VALUES(t,pay2,fd,fa,1000);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T774 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T774 Exact demand limit';
 actual := '00000';
 BEGIN
  UPDATE finance.demand SET amount=1999 WHERE tenant_id=t AND id=fd;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T775 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T775 Demand reduction rejected';
 INSERT INTO finance.scholarship_provider VALUES(t,p,'GOV','Government','GOVERNMENT');
 INSERT INTO finance.scholarship_scheme VALUES(t,s,p,'MERIT',1,'Merit','{}','ACTIVE');
 INSERT INTO finance.scholarship_budget VALUES(t,b,s,y,'INR',10000);
 INSERT INTO finance.scholarship_application(tenant_id,id,scheme_id,enrollment_id,requested_by,status,reviewed_by) VALUES(t,a,s,n,m,'APPROVED',q);
 INSERT INTO finance.scholarship_award VALUES(t,w,a,s,n,b,'INR',1000,'ACTIVE');
 INSERT INTO finance.scholarship_disbursement(tenant_id,id,award_id,enrollment_id,currency,amount,idempotency_key,method) VALUES(t,d,w,n,'INR',500,'D1','FEE_CREDIT');
 UPDATE finance.allocation SET amount=500 WHERE tenant_id=t AND payment_id=pay2;
 actual := '00000';
 BEGIN
  INSERT INTO finance.scholarship_fee_credit(tenant_id,disbursement_id,enrollment_id,currency,account_id,demand_id,amount) VALUES(t,d,n,'INR',fa,fd,500);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T776 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T776 Pending scholarship credit rejected';
 actual := '00000';
 BEGIN
  UPDATE finance.scholarship_disbursement SET status='SETTLED',settled_at=now() WHERE tenant_id=t AND id=d;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T777 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T777 Settle scholarship';
 actual := '00000';
 BEGIN
  INSERT INTO finance.scholarship_fee_credit(tenant_id,disbursement_id,enrollment_id,currency,account_id,demand_id,amount) VALUES(t,d,n,'INR',fa,fd,500);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T778 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T778 Combined exact demand limit';
 actual := '00000';
 BEGIN
  UPDATE finance.allocation SET amount=501 WHERE tenant_id=t AND payment_id=pay2;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T779 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T779 Combined scholarship and payment overflow';
 actual := '00000';
 BEGIN
  UPDATE finance.scholarship_disbursement SET amount=499 WHERE tenant_id=t AND id=d;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T780 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T780 Disbursement reduction rejected';
 actual := '00000';
 BEGIN
  UPDATE finance.scholarship_disbursement SET status='FAILED' WHERE tenant_id=t AND id=d;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T781 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T781 Disbursement status change rejected';
 actual := '00000';
 BEGIN
  UPDATE finance.allocation SET amount=499 WHERE tenant_id=t AND payment_id=pay2;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T782 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T782 Release demand capacity';
 actual := '00000';
 BEGIN
  UPDATE finance.scholarship_fee_credit SET amount=501 WHERE tenant_id=t AND disbursement_id=d;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T783 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T783 Disbursement credit overflow';
 SET LOCAL ROLE etutor_finance_probe;
 PERFORM set_config('app.tenant_id','',true);
 IF EXISTS(SELECT 1 FROM finance.payment) OR EXISTS(SELECT 1 FROM finance.transaction_guard) THEN RAISE EXCEPTION 'DB-T806 missing context leaked finance'; END IF;
 RAISE NOTICE 'PASS: DB-T806 missing context fails closed';
 PERFORM set_config('app.tenant_id',t::text,true);
 UPDATE finance.allocation SET amount=498 WHERE tenant_id=t AND payment_id=pay2;
 IF NOT FOUND THEN RAISE EXCEPTION 'DB-T807 valid mutation blocked'; END IF;
 RAISE NOTICE 'PASS: DB-T807 restricted valid allocation update';
 BEGIN
  UPDATE finance.allocation SET amount=1001 WHERE tenant_id=t AND payment_id=pay2;
  RAISE EXCEPTION 'DB-T808 overflow accepted';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T808 restricted overflow rejected';
 PERFORM set_config('app.tenant_id',gen_random_uuid()::text,true);
 IF EXISTS(SELECT 1 FROM finance.payment) OR EXISTS(SELECT 1 FROM finance.allocation) OR EXISTS(SELECT 1 FROM finance.transaction_guard) THEN RAISE EXCEPTION 'DB-T809 cross tenant read'; END IF;
 RAISE NOTICE 'PASS: DB-T809 cross tenant read blocked';
 UPDATE finance.allocation SET amount=1 WHERE tenant_id=t;
 IF FOUND THEN RAISE EXCEPTION 'DB-T810 cross tenant update'; END IF;
 RAISE NOTICE 'PASS: DB-T810 cross tenant update blocked';
 BEGIN
  INSERT INTO finance.allocation VALUES(t,pay,fd,fa,1);
  RAISE EXCEPTION 'DB-T811 cross tenant insert accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T811 cross tenant insert blocked';
 PERFORM set_config('app.tenant_id',t::text,true);
 BEGIN
  TRUNCATE finance.allocation;
  RAISE EXCEPTION 'DB-T812 truncate accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T812 truncate denied';
 BEGIN
  DELETE FROM finance.transaction_guard WHERE tenant_id=t;
  RAISE EXCEPTION 'DB-T813 guard delete accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T813 guard delete denied';
 RESET ROLE;
END $$;
ROLLBACK;
