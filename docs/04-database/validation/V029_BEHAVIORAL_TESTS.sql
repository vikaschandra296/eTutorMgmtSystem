BEGIN;
DO $$
DECLARE
 t uuid := gen_random_uuid();
 a uuid := gen_random_uuid();
 b uuid := gen_random_uuid();
 j uuid := gen_random_uuid();
 m uuid := gen_random_uuid();
 q uuid := gen_random_uuid();
 r uuid := gen_random_uuid();
 actual text;
BEGIN
 INSERT INTO platform.tenant(id,slug,display_name,status) VALUES(t,'test-'||t,'Ledger Test','ACTIVE');
 PERFORM set_config('app.tenant_id',t::text,true);
 INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES(t,m,'test','maker','ACTIVE'),(t,q,'test','checker','ACTIVE');
 actual := '00000';
 BEGIN
  INSERT INTO finance.ledger_account VALUES(t,a,'CASH','Cash','ASSET','INR'),(t,b,'REV','Revenue','REVENUE','INR');
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T628 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T628 Create ledger accounts';
 actual := '00000';
 BEGIN
  INSERT INTO finance.journal(tenant_id,id,currency,reference,effective_on,created_by) VALUES(t,j,'INR','J1',current_date,m);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T629 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T629 Create draft journal';
 actual := '00000';
 BEGIN
  UPDATE finance.journal SET status='POSTED',posted_by=q,posted_at=now() WHERE tenant_id=t AND id=j;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T630 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T630 Empty posting rejected';
 actual := '00000';
 BEGIN
  INSERT INTO finance.journal_line VALUES(t,j,1,a,'INR',100,0);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T631 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T631 Debit line accepted';
 actual := '00000';
 BEGIN
  UPDATE finance.journal SET status='POSTED',posted_by=q,posted_at=now() WHERE tenant_id=t AND id=j;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T632 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T632 Unbalanced posting rejected';
 actual := '00000';
 BEGIN
  INSERT INTO finance.journal_line VALUES(t,j,2,b,'INR',100,100);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T633 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T633 Both debit and credit rejected';
 actual := '00000';
 BEGIN
  INSERT INTO finance.journal_line VALUES(t,j,2,b,'INR',0,100);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T634 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T634 Credit line accepted';
 actual := '00000';
 BEGIN
  UPDATE finance.journal SET status='POSTED',posted_by=m,posted_at=now() WHERE tenant_id=t AND id=j;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T635 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T635 Self posting rejected';
 actual := '00000';
 BEGIN
  UPDATE finance.journal SET status='POSTED',posted_by=q,posted_at=now() WHERE tenant_id=t AND id=j;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T636 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T636 Balanced posting accepted';
 actual := '00000';
 BEGIN
  UPDATE finance.journal SET reference='J2' WHERE tenant_id=t AND id=j;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T637 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T637 Posted journal update rejected';
 actual := '00000';
 BEGIN
  UPDATE finance.journal_line SET debit=200 WHERE tenant_id=t AND journal_id=j AND line_no=1;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T638 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T638 Posted line update rejected';
 actual := '00000';
 BEGIN
  DELETE FROM finance.journal_line WHERE tenant_id=t AND journal_id=j AND line_no=1;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T639 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T639 Posted line delete rejected';
 actual := '00000';
 BEGIN
  INSERT INTO finance.journal_line VALUES(t,j,3,a,'INR',10,0);
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T640 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T640 Posted line insertion rejected';
 actual := '00000';
 BEGIN
  DELETE FROM finance.journal WHERE tenant_id=t AND id=j;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T641 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T641 Posted journal delete rejected';
 actual := '00000';
 BEGIN
  INSERT INTO finance.reconciliation_item(tenant_id,id,provider,provider_account,external_reference,currency,amount,received_at) VALUES(t,r,'TEST','A','R1','INR',100,now());
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '00000' THEN RAISE EXCEPTION 'FAIL: DB-T642 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T642 Unmatched reconciliation accepted';
 actual := '00000';
 BEGIN
  UPDATE finance.reconciliation_item SET status='MATCHED' WHERE tenant_id=t AND id=r;
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23514' THEN RAISE EXCEPTION 'FAIL: DB-T643 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T643 Match without payment rejected';
 actual := '00000';
 BEGIN
  INSERT INTO finance.reconciliation_item(tenant_id,id,provider,provider_account,external_reference,currency,amount,received_at) VALUES(t,gen_random_uuid(),'TEST','A','R1','INR',100,now());
  IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual <> '23505' THEN RAISE EXCEPTION 'FAIL: DB-T644 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T644 Duplicate external reference rejected';
 IF NOT EXISTS(SELECT 1 FROM finance.journal WHERE tenant_id=t AND id=j AND status='POSTED') OR (SELECT count(*) FROM finance.journal_line WHERE tenant_id=t AND journal_id=j)<>2 THEN RAISE EXCEPTION 'Final assertion failed'; END IF;
 RAISE NOTICE 'SUCCESS: All 17 ledger integrity tests passed';
END $$;
ROLLBACK;
