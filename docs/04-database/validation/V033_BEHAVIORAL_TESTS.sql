BEGIN;
CREATE ROLE etutor_finance_runtime_probe NOLOGIN NOSUPERUSER NOBYPASSRLS;
GRANT USAGE ON SCHEMA finance TO etutor_finance_runtime_probe;
GRANT SELECT,INSERT,UPDATE ON finance.allocation TO etutor_finance_runtime_probe;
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

 SET LOCAL ROLE etutor_finance_runtime_probe;
 INSERT INTO finance.allocation VALUES(t,pay,fd,fa,800);
 IF NOT FOUND THEN RAISE EXCEPTION 'Valid allocation failed'; END IF;
 RAISE NOTICE 'PASS: DB-T814 valid allocation without internal grants';
 BEGIN
 UPDATE finance.allocation SET amount=1001 WHERE tenant_id=t AND payment_id=pay;
 RAISE EXCEPTION 'Overflow accepted';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T815 overflow rejected without internal grants';
 BEGIN
  PERFORM 1 FROM finance.transaction_guard;
  RAISE EXCEPTION 'Unauthorized operation succeeded';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T816 guard read denied';
 BEGIN
  UPDATE finance.transaction_guard SET revision=0 WHERE tenant_id=t;
  RAISE EXCEPTION 'Unauthorized operation succeeded';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T817 guard update denied';
 BEGIN
  INSERT INTO finance.transaction_guard VALUES(t,0);
  RAISE EXCEPTION 'Unauthorized operation succeeded';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T818 guard insert denied';
 BEGIN
  DELETE FROM finance.transaction_guard WHERE tenant_id=t;
  RAISE EXCEPTION 'Unauthorized operation succeeded';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T819 guard delete denied';
 BEGIN
  PERFORM finance.validate_financial_totals(t);
  RAISE EXCEPTION 'Unauthorized operation succeeded';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T820 direct validator execution denied';
 PERFORM set_config('app.tenant_id','',true);
 BEGIN
 INSERT INTO finance.allocation VALUES(t,pay,fd,fa,1);
 RAISE EXCEPTION 'Missing context accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T821 missing context rejected';
 PERFORM set_config('app.tenant_id',gen_random_uuid()::text,true);
 BEGIN
 INSERT INTO finance.allocation VALUES(t,pay,fd,fa,1);
 RAISE EXCEPTION 'Wrong context accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 RAISE NOTICE 'PASS: DB-T822 incorrect context rejected';
 RESET ROLE;
 IF (SELECT amount FROM finance.allocation WHERE tenant_id=t AND payment_id=pay) IS DISTINCT FROM 800::numeric THEN RAISE EXCEPTION 'Balance changed'; END IF;
 RAISE NOTICE 'PASS: DB-T823 rejected operations preserve allocation';
END $$;
ROLLBACK;
