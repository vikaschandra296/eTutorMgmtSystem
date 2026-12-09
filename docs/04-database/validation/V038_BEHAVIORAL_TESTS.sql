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
 full_state text;
 targeted_state text;
 scenario record;
 second_installment uuid := gen_random_uuid();
 refund2 uuid := gen_random_uuid();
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
 INSERT INTO finance.installment VALUES(t,second_installment,fs,fh,'2027-06-01',2000);
 INSERT INTO finance.demand VALUES(t,d2,fa,second_installment,2000,'2027-06-01');
 UPDATE finance.payment SET status='SETTLED' WHERE tenant_id=t AND id=pay2;
 INSERT INTO finance.allocation VALUES(t,pay,fd,fa,800),(t,pay2,d2,fa,1200);
 INSERT INTO finance.refund_request(tenant_id,id,payment_id,amount,requested_by,status) VALUES(t,refund,pay,100,m,'REQUESTED');
 INSERT INTO finance.scholarship_provider VALUES(t,p,'GOV','Government','GOVERNMENT');
 INSERT INTO finance.scholarship_scheme VALUES(t,s,p,'MERIT',1,'Merit','{}','ACTIVE');
 INSERT INTO finance.scholarship_budget VALUES(t,b,s,y,'INR',10000);
 INSERT INTO finance.scholarship_application(tenant_id,id,scheme_id,enrollment_id,requested_by,status,reviewed_by) VALUES(t,a,s,n,m,'APPROVED',q);
 INSERT INTO finance.scholarship_award VALUES(t,w,a,s,n,b,'INR',1000,'ACTIVE');
 INSERT INTO finance.scholarship_disbursement(tenant_id,id,award_id,enrollment_id,currency,amount,idempotency_key,method) VALUES(t,d,w,n,'INR',500,'D1','FEE_CREDIT');
 UPDATE finance.scholarship_disbursement SET status='SETTLED',settled_at=now() WHERE tenant_id=t AND id=d;
 INSERT INTO finance.scholarship_fee_credit(tenant_id,disbursement_id,enrollment_id,currency,account_id,demand_id,amount) VALUES(t,d,n,'INR',fa,fd,400);
 -- Each scenario runs twice against identical starting data, using a subtransaction rollback.
 -- The full-validator arm temporarily disables only the AFTER triggers, never the tenant guard.
 FOR scenario IN SELECT * FROM (VALUES
 (881,format('UPDATE finance.allocation SET demand_id=%L WHERE tenant_id=%L AND payment_id=%L',d2,t,pay),'00000'),
 (882,format('UPDATE finance.allocation SET payment_id=%L WHERE tenant_id=%L AND payment_id=%L',pay,t,pay2),'23514'),
 (883,format('DELETE FROM finance.allocation WHERE tenant_id=%L AND payment_id=%L',t,pay),'00000'),
 (884,format('UPDATE finance.allocation SET amount=amount+300 WHERE tenant_id=%L',t),'23514'),
 (885,format('UPDATE finance.refund_request SET payment_id=%L WHERE tenant_id=%L AND id=%L',pay2,t,refund),'00000'),
 (886,format('UPDATE finance.refund_request SET amount=201 WHERE tenant_id=%L AND id=%L',t,refund),'23514'),
 (887,format('DELETE FROM finance.refund_request WHERE tenant_id=%L AND id=%L',t,refund),'00000'),
 (888,format('UPDATE finance.scholarship_fee_credit SET demand_id=%L WHERE tenant_id=%L AND disbursement_id=%L',d2,t,d),'00000'),
 (889,format('UPDATE finance.scholarship_fee_credit SET amount=501 WHERE tenant_id=%L AND disbursement_id=%L',t,d),'23514'),
 (890,format('DELETE FROM finance.scholarship_fee_credit WHERE tenant_id=%L AND disbursement_id=%L',t,d),'00000'),
 (891,format('UPDATE finance.demand SET amount=1199 WHERE tenant_id=%L AND id=%L',t,fd),'23514'),
 (892,format('UPDATE finance.scholarship_disbursement SET amount=399 WHERE tenant_id=%L AND id=%L',t,d),'23514'),
 (893,format('INSERT INTO finance.refund_request(tenant_id,id,payment_id,amount,requested_by,status) VALUES(%L,%L,%L,100,%L,''REQUESTED'')',t,refund2,pay,m),'00000')
 ) AS cases(id,stmt,expected) LOOP
  BEGIN
   EXECUTE scenario.stmt;
   RAISE EXCEPTION 'probe rollback' USING ERRCODE='PZ001';
  EXCEPTION WHEN OTHERS THEN
   GET STACKED DIAGNOSTICS targeted_state=RETURNED_SQLSTATE;
  END;
  BEGIN
   ALTER TABLE finance.payment DISABLE TRIGGER financial_mutation_check;
   ALTER TABLE finance.demand DISABLE TRIGGER financial_mutation_check;
   ALTER TABLE finance.allocation DISABLE TRIGGER financial_mutation_check;
   ALTER TABLE finance.refund_request DISABLE TRIGGER financial_mutation_check;
   ALTER TABLE finance.scholarship_disbursement DISABLE TRIGGER financial_mutation_check;
   ALTER TABLE finance.scholarship_fee_credit DISABLE TRIGGER financial_mutation_check;
   EXECUTE scenario.stmt;
   PERFORM finance.validate_financial_totals(t);
   RAISE EXCEPTION 'probe rollback' USING ERRCODE='PZ001';
  EXCEPTION WHEN OTHERS THEN
   GET STACKED DIAGNOSTICS full_state=RETURNED_SQLSTATE;
  END;
  IF targeted_state='PZ001' THEN targeted_state:='00000'; END IF;
  IF full_state='PZ001' THEN full_state:='00000'; END IF;
  IF targeted_state<>scenario.expected OR full_state<>scenario.expected THEN
   RAISE EXCEPTION 'DB-T% expected %, targeted %, full %',scenario.id,scenario.expected,targeted_state,full_state;
  END IF;
  RAISE NOTICE 'PASS: DB-T% targeted/full equivalence',scenario.id;
 END LOOP;
 PERFORM finance.validate_financial_totals(t);
 IF (SELECT count(*) FROM finance.allocation WHERE tenant_id=t)<>2 OR (SELECT sum(amount) FROM finance.allocation WHERE tenant_id=t)<>2000 OR (SELECT sum(amount) FROM finance.refund_request WHERE tenant_id=t)<>100 OR (SELECT sum(amount) FROM finance.scholarship_fee_credit WHERE tenant_id=t)<>400 THEN RAISE EXCEPTION 'Probe rollback failed'; END IF;
 RAISE NOTICE 'PASS: DB-T894 fixture balances preserved';
END $$;
ROLLBACK;
