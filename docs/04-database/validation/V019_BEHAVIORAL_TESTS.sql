BEGIN;
DO $$
DECLARE
 t uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); m uuid:=gen_random_uuid(); k uuid:=gen_random_uuid(); f uuid:=gen_random_uuid(); f2 uuid:=gen_random_uuid(); s uuid:=gen_random_uuid(); s2 uuid:=gen_random_uuid(); otherstep uuid:=gen_random_uuid(); i uuid:=gen_random_uuid(); a uuid:=gen_random_uuid(); e uuid:=gen_random_uuid(); n integer; actual text;
BEGIN
 SELECT count(*) INTO n FROM pg_indexes WHERE schemaname='workflow' AND indexname IN ('workflow_open_tasks','workflow_member_tasks','workflow_pending_escalations');
 IF n<>3 THEN RAISE EXCEPTION 'Expected 3 indexes, got %',n; END IF;
 RAISE NOTICE 'STRUCTURE: Workflow critical indexes = %',n;
 INSERT INTO platform.tenant(id,slug,display_name,status) VALUES(t,'test-'||t,'Workflow Test','ACTIVE');
 INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES(t,b,'MAIN','Main','ACTIVE');
 INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES(t,m,'test','maker','ACTIVE'),(t,k,'test','checker','ACTIVE');
 INSERT INTO workflow.definition VALUES(t,f2,'OTHER',1,'Other','PUBLISHED');
 INSERT INTO workflow.step VALUES(t,f2,otherstep,1,'Other','APPROVE',60);
 actual:='00000';
 BEGIN
 INSERT INTO workflow.definition VALUES(t,f,'APP',1,'Approval','PUBLISHED');
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T345 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T345 Valid workflow definition';
 actual:='00000';
 BEGIN
 INSERT INTO workflow.definition VALUES(t,gen_random_uuid(),'APP',1,'Approval','DRAFT');
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23505' THEN RAISE EXCEPTION 'FAIL: DB-T346 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T346 Duplicate workflow revision rejected';
 actual:='00000';
 BEGIN
 UPDATE workflow.definition SET revision=0 WHERE tenant_id=t AND id=f;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T347 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T347 Zero workflow revision rejected';
 actual:='00000';
 BEGIN
 UPDATE workflow.definition SET status='INVALID' WHERE tenant_id=t AND id=f;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T348 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T348 Invalid definition status rejected';
 actual:='00000';
 BEGIN
 INSERT INTO workflow.step VALUES(t,f,s,1,'Review','APPROVE',60);
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T349 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T349 Valid approval step';
 actual:='00000';
 BEGIN
 INSERT INTO workflow.step VALUES(t,f,gen_random_uuid(),1,'Review','APPROVE',60);
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23505' THEN RAISE EXCEPTION 'FAIL: DB-T350 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T350 Duplicate step sequence rejected';
 actual:='00000';
 BEGIN
 UPDATE workflow.step SET sequence_no=0 WHERE tenant_id=t AND definition_id=f AND id=s;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T351 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T351 Zero step sequence rejected';
 actual:='00000';
 BEGIN
 UPDATE workflow.step SET sla_minutes=0 WHERE tenant_id=t AND definition_id=f AND id=s;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T352 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T352 Invalid SLA duration rejected';
 INSERT INTO workflow.step VALUES(t,f,s2,2,'Second review','APPROVE',60);
 actual:='00000';
 BEGIN
 INSERT INTO workflow.instance(tenant_id,id,definition_id,branch_id,resource_type,resource_id,requested_by,idempotency_key,status) VALUES(t,i,f,b,'TEST',gen_random_uuid(),m,'REQ1','OPEN');
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T353 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T353 Valid workflow instance';
 actual:='00000';
 BEGIN
 INSERT INTO workflow.instance(tenant_id,id,definition_id,branch_id,resource_type,resource_id,requested_by,idempotency_key,status) VALUES(t,gen_random_uuid(),f,b,'TEST',gen_random_uuid(),m,'REQ1','OPEN');
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23505' THEN RAISE EXCEPTION 'FAIL: DB-T354 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T354 Duplicate instance key rejected';
 actual:='00000';
 BEGIN
 UPDATE workflow.instance SET status='APPROVED' WHERE tenant_id=t AND id=i;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T355 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T355 Missing closure timestamp rejected';
 actual:='00000';
 BEGIN
 INSERT INTO workflow.decision(tenant_id,instance_id,definition_id,step_id,requested_by,decided_by,outcome) VALUES(t,i,f,s,m,k,'APPROVED');
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T356 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T356 Valid independent approval';
 actual:='00000';
 BEGIN
 INSERT INTO workflow.decision(tenant_id,instance_id,definition_id,step_id,requested_by,decided_by,outcome) VALUES(t,i,f,s2,m,m,'APPROVED');
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T357 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T357 Self-approval rejected';
 actual:='00000';
 BEGIN
 INSERT INTO workflow.decision(tenant_id,instance_id,definition_id,step_id,requested_by,decided_by,outcome) VALUES(t,i,f,s2,m,k,'REJECTED');
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T358 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T358 Missing rejection reason rejected';
 actual:='00000';
 BEGIN
 INSERT INTO workflow.decision(tenant_id,instance_id,definition_id,step_id,requested_by,decided_by,outcome) VALUES(t,i,f,s,m,k,'APPROVED');
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23505' THEN RAISE EXCEPTION 'FAIL: DB-T359 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T359 Duplicate step decision rejected';
 actual:='00000';
 BEGIN
 INSERT INTO workflow.decision(tenant_id,instance_id,definition_id,step_id,requested_by,decided_by,outcome) VALUES(t,i,f,otherstep,m,k,'APPROVED');
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23503' THEN RAISE EXCEPTION 'FAIL: DB-T360 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T360 Incorrect workflow step rejected';
 actual:='00000';
 BEGIN
 UPDATE workflow.instance SET status='APPROVED',closed_at=now() WHERE tenant_id=t AND id=i;
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T361 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T361 Valid workflow closure';
 actual:='00000';
 BEGIN
 INSERT INTO workflow.task(tenant_id,id,branch_id,instance_id,title,created_by,priority,status,due_at) VALUES(t,a,b,i,'Review',m,'HIGH','OPEN',now()+interval '1 day');
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T362 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T362 Valid administrative task';
 actual:='00000';
 BEGIN
 UPDATE workflow.task SET title=' ' WHERE tenant_id=t AND id=a;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T363 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T363 Empty task title rejected';
 actual:='00000';
 BEGIN
 UPDATE workflow.task SET priority='INVALID' WHERE tenant_id=t AND id=a;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T364 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T364 Invalid task priority rejected';
 actual:='00000';
 BEGIN
 UPDATE workflow.task SET due_at=created_at-interval '1 second' WHERE tenant_id=t AND id=a;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T365 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T365 Invalid task deadline rejected';
 actual:='00000';
 BEGIN
 INSERT INTO workflow.task_assignment(tenant_id,task_id,membership_id,assigned_by) VALUES(t,a,k,m);
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T366 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T366 Valid task assignment';
 actual:='00000';
 BEGIN
 INSERT INTO workflow.task_assignment(tenant_id,task_id,membership_id,assigned_by) VALUES(t,a,k,m);
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23505' THEN RAISE EXCEPTION 'FAIL: DB-T367 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T367 Duplicate assignment rejected';
 actual:='00000';
 BEGIN
 INSERT INTO workflow.task_assignment(tenant_id,task_id,membership_id,assigned_by) VALUES(t,a,gen_random_uuid(),m);
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23503' THEN RAISE EXCEPTION 'FAIL: DB-T368 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T368 Invalid assignee rejected';
 actual:='00000';
 BEGIN
 INSERT INTO workflow.task_history(tenant_id,id,task_id,actor_id,from_status,to_status) VALUES(t,gen_random_uuid(),a,k,'OPEN','IN_PROGRESS');
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T369 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T369 Valid task status history';
 actual:='00000';
 BEGIN
 INSERT INTO workflow.task_history(tenant_id,id,task_id,actor_id,from_status,to_status) VALUES(t,gen_random_uuid(),a,k,'OPEN','OPEN');
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T370 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T370 Identical status rejected';
 actual:='00000';
 BEGIN
 UPDATE workflow.task SET status='COMPLETED' WHERE tenant_id=t AND id=a;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T371 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T371 Missing completion timestamp rejected';
 actual:='00000';
 BEGIN
 UPDATE workflow.task SET status='COMPLETED',completed_at=now() WHERE tenant_id=t AND id=a;
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T372 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T372 Valid task completion';
 actual:='00000';
 BEGIN
 INSERT INTO workflow.escalation(tenant_id,id,task_id,level_no,recipient_id,scheduled_at,status) VALUES(t,e,a,1,k,now(),'PENDING');
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T373 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T373 Valid escalation schedule';
 actual:='00000';
 BEGIN
 INSERT INTO workflow.escalation(tenant_id,id,task_id,level_no,recipient_id,scheduled_at,status) VALUES(t,gen_random_uuid(),a,1,k,now(),'PENDING');
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23505' THEN RAISE EXCEPTION 'FAIL: DB-T374 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T374 Duplicate escalation level rejected';
 actual:='00000';
 BEGIN
 UPDATE workflow.escalation SET status='SENT' WHERE tenant_id=t AND id=e;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T375 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T375 Missing escalation sent timestamp rejected';
 actual:='00000';
 BEGIN
 UPDATE workflow.escalation SET status='SENT',sent_at=now() WHERE tenant_id=t AND id=e;
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T376 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T376 Valid escalation completion';
 IF NOT EXISTS(SELECT 1 FROM workflow.task WHERE tenant_id=t AND id=a AND status='COMPLETED' AND completed_at IS NOT NULL) OR NOT EXISTS(SELECT 1 FROM workflow.decision WHERE tenant_id=t AND instance_id=i AND step_id=s AND decided_by=k) OR NOT EXISTS(SELECT 1 FROM workflow.escalation WHERE tenant_id=t AND id=e AND status='SENT' AND sent_at IS NOT NULL) THEN RAISE EXCEPTION 'Final integrity assertion failed'; END IF;
 RAISE NOTICE 'VERIFIED: Approval, task completion and escalation preserved';
 RAISE NOTICE 'SUCCESS: All 32 workflow integrity tests passed';
END $$;
ROLLBACK;
