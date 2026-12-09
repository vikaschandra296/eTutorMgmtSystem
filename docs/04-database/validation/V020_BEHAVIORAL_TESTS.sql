BEGIN;
DO $$
DECLARE
 t uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); b2 uuid:=gen_random_uuid(); m uuid:=gen_random_uuid(); d uuid:=gen_random_uuid(); d2 uuid:=gen_random_uuid(); s uuid:=gen_random_uuid(); u uuid:=gen_random_uuid(); a uuid:=gen_random_uuid(); h uuid:=gen_random_uuid(); w uuid:=gen_random_uuid(); l uuid:=gen_random_uuid(); n integer; actual text;
BEGIN
 SELECT count(*) INTO n FROM pg_indexes WHERE schemaname='reporting' AND indexname IN ('reporting_due_schedules','reporting_queued_runs','reporting_expiring_artifacts');
 IF n<>3 THEN RAISE EXCEPTION 'Expected 3 indexes, got %',n; END IF;
 RAISE NOTICE 'STRUCTURE: Reporting critical indexes = %',n;
 INSERT INTO platform.tenant(id,slug,display_name,status) VALUES(t,'test-'||t,'Reporting Test','ACTIVE');
 INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES(t,b,'MAIN','Main','ACTIVE'),(t,b2,'OTHER','Other','ACTIVE');
 INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES(t,m,'test','reporter','ACTIVE');
 INSERT INTO reporting.definition(tenant_id,id,code,revision,name,handler_key,permission_code,status) VALUES(t,d2,'OTHER',1,'Other','other','report.read','PUBLISHED');
 actual:='00000';
 BEGIN
 INSERT INTO reporting.definition(tenant_id,id,code,revision,name,handler_key,permission_code,status) VALUES(t,d,'ATT',1,'Attendance','attendance','report.read','PUBLISHED');
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T377 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T377 Valid report definition';
 actual:='00000';
 BEGIN
 INSERT INTO reporting.definition(tenant_id,id,code,revision,name,handler_key,permission_code,status) VALUES(t,gen_random_uuid(),'ATT',1,'Attendance','attendance','report.read','DRAFT');
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23505' THEN RAISE EXCEPTION 'FAIL: DB-T378 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T378 Duplicate report revision rejected';
 actual:='00000';
 BEGIN
 UPDATE reporting.definition SET revision=0 WHERE tenant_id=t AND id=d;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T379 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T379 Zero report revision rejected';
 actual:='00000';
 BEGIN
 UPDATE reporting.definition SET handler_key=' ' WHERE tenant_id=t AND id=d;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T380 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T380 Empty report handler rejected';
 actual:='00000';
 BEGIN
 UPDATE reporting.definition SET permission_code=' ' WHERE tenant_id=t AND id=d;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T381 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T381 Empty permission identifier rejected';
 actual:='00000';
 BEGIN
 UPDATE reporting.definition SET parameter_schema='[]' WHERE tenant_id=t AND id=d;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T382 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T382 Invalid parameter schema rejected';
 actual:='00000';
 BEGIN
 INSERT INTO reporting.schedule(tenant_id,id,definition_id,branch_id,created_by,cadence,timezone,next_run_at) VALUES(t,s,d,b,m,'DAILY','Asia/Kolkata',now()+interval '1 day');
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T383 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T383 Valid report schedule';
 actual:='00000';
 BEGIN
 PERFORM 1 FROM reporting.schedule WHERE tenant_id=t AND id=s AND NOT enabled;
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T384 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T384 Default disabled schedule verified';
 actual:='00000';
 BEGIN
 UPDATE reporting.schedule SET cadence='INVALID' WHERE tenant_id=t AND id=s;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T385 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T385 Invalid scheduling cadence rejected';
 actual:='00000';
 BEGIN
 UPDATE reporting.schedule SET timezone=' ' WHERE tenant_id=t AND id=s;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T386 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T386 Empty timezone rejected';
 actual:='00000';
 BEGIN
 INSERT INTO reporting.run(tenant_id,id,definition_id,branch_id,schedule_id,requested_by,idempotency_key,status) VALUES(t,u,d,b,s,m,'RUN1','QUEUED');
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T387 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T387 Valid report execution';
 actual:='00000';
 BEGIN
 INSERT INTO reporting.run(tenant_id,id,definition_id,branch_id,schedule_id,requested_by,idempotency_key,status) VALUES(t,gen_random_uuid(),d,b,s,m,'RUN1','QUEUED');
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23505' THEN RAISE EXCEPTION 'FAIL: DB-T388 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T388 Duplicate execution idempotency key rejected';
 actual:='00000';
 BEGIN
 INSERT INTO reporting.run(tenant_id,id,definition_id,branch_id,schedule_id,requested_by,idempotency_key,status) VALUES(t,gen_random_uuid(),d2,b,s,m,'RUN2','QUEUED');
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23503' THEN RAISE EXCEPTION 'FAIL: DB-T389 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T389 Incorrect schedule definition rejected';
 actual:='00000';
 BEGIN
 INSERT INTO reporting.run(tenant_id,id,definition_id,branch_id,schedule_id,requested_by,idempotency_key,status) VALUES(t,gen_random_uuid(),d,b2,s,m,'RUN2','QUEUED');
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23503' THEN RAISE EXCEPTION 'FAIL: DB-T390 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T390 Incorrect schedule branch rejected';
 actual:='00000';
 BEGIN
 UPDATE reporting.run SET parameters='[]' WHERE tenant_id=t AND id=u;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T391 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T391 Invalid execution parameters rejected';
 actual:='00000';
 BEGIN
 UPDATE reporting.run SET status='RUNNING' WHERE tenant_id=t AND id=u;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T392 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T392 Missing execution start timestamp rejected';
 actual:='00000';
 BEGIN
 UPDATE reporting.run SET status='SUCCEEDED',started_at=now(),row_count=5 WHERE tenant_id=t AND id=u;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T393 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T393 Missing completion timestamp rejected';
 actual:='00000';
 BEGIN
 UPDATE reporting.run SET status='SUCCEEDED',started_at=now(),finished_at=now() WHERE tenant_id=t AND id=u;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T394 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T394 Missing successful report row count rejected';
 actual:='00000';
 BEGIN
 UPDATE reporting.run SET status='FAILED',finished_at=now() WHERE tenant_id=t AND id=u;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T395 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T395 Missing failure error code rejected';
 actual:='00000';
 BEGIN
 UPDATE reporting.run SET status='SUCCEEDED',started_at=now(),finished_at=now(),row_count=5 WHERE tenant_id=t AND id=u;
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T396 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T396 Valid successful execution';
 actual:='00000';
 BEGIN
 INSERT INTO reporting.artifact(tenant_id,id,run_id,format,object_key,size_bytes,sha256,expires_at) VALUES(t,a,u,'PDF','test/'||t||'/report.pdf',100,repeat('a',64),now()+interval '1 day');
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T397 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T397 Valid report artifact';
 actual:='00000';
 BEGIN
 UPDATE reporting.artifact SET format='EXE' WHERE tenant_id=t AND id=a;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T398 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T398 Invalid export format rejected';
 actual:='00000';
 BEGIN
 UPDATE reporting.artifact SET size_bytes=-1 WHERE tenant_id=t AND id=a;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T399 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T399 Negative artifact size rejected';
 actual:='00000';
 BEGIN
 UPDATE reporting.artifact SET sha256='invalid' WHERE tenant_id=t AND id=a;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T400 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T400 Invalid checksum rejected';
 actual:='00000';
 BEGIN
 UPDATE reporting.artifact SET expires_at=created_at WHERE tenant_id=t AND id=a;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T401 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T401 Invalid artifact expiration rejected';
 actual:='00000';
 BEGIN
 INSERT INTO reporting.artifact(tenant_id,id,run_id,format,object_key,size_bytes,sha256,expires_at) VALUES(t,gen_random_uuid(),u,'PDF','test/'||t||'/other.pdf',100,repeat('a',64),now()+interval '1 day');
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23505' THEN RAISE EXCEPTION 'FAIL: DB-T402 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T402 Duplicate export format rejected';
 actual:='00000';
 BEGIN
 INSERT INTO reporting.dashboard(tenant_id,id,owner_id,branch_id,name) VALUES(t,h,m,b,'Overview');
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T403 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T403 Valid dashboard creation';
 actual:='00000';
 BEGIN
 INSERT INTO reporting.dashboard(tenant_id,id,owner_id,branch_id,name) VALUES(t,gen_random_uuid(),m,b,'Overview');
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23505' THEN RAISE EXCEPTION 'FAIL: DB-T404 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T404 Duplicate dashboard name rejected';
 actual:='00000';
 BEGIN
 INSERT INTO reporting.widget(tenant_id,id,dashboard_id,definition_id,position,kind) VALUES(t,w,h,d,0,'KPI');
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T405 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T405 Valid dashboard widget';
 actual:='00000';
 BEGIN
 INSERT INTO reporting.widget(tenant_id,id,dashboard_id,definition_id,position,kind) VALUES(t,gen_random_uuid(),h,d,0,'TABLE');
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23505' THEN RAISE EXCEPTION 'FAIL: DB-T406 expected 23505, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T406 Duplicate widget position rejected';
 actual:='00000';
 BEGIN
 UPDATE reporting.widget SET kind='INVALID' WHERE tenant_id=t AND id=w;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T407 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T407 Invalid widget type rejected';
 actual:='00000';
 BEGIN
 INSERT INTO reporting.access_log(tenant_id,id,artifact_id,actor_id,outcome) VALUES(t,l,a,m,'ALLOWED');
 IF NOT FOUND THEN RAISE EXCEPTION 'No row affected'; END IF;
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'00000' THEN RAISE EXCEPTION 'FAIL: DB-T408 expected 00000, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T408 Valid artifact access log';
 actual:='00000';
 BEGIN
 UPDATE reporting.access_log SET outcome='INVALID' WHERE tenant_id=t AND id=l;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23514' THEN RAISE EXCEPTION 'FAIL: DB-T409 expected 23514, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T409 Invalid access outcome rejected';
 actual:='00000';
 BEGIN
 UPDATE reporting.access_log SET actor_id=gen_random_uuid() WHERE tenant_id=t AND id=l;
 
 EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>'23503' THEN RAISE EXCEPTION 'FAIL: DB-T410 expected 23503, got %',actual; END IF;
 RAISE NOTICE 'PASS: DB-T410 Invalid access actor rejected';
 IF NOT EXISTS(SELECT 1 FROM reporting.run WHERE tenant_id=t AND id=u AND status='SUCCEEDED' AND row_count=5) OR NOT EXISTS(SELECT 1 FROM reporting.artifact WHERE tenant_id=t AND id=a AND format='PDF' AND size_bytes=100) OR NOT EXISTS(SELECT 1 FROM reporting.widget WHERE tenant_id=t AND id=w AND kind='KPI') OR NOT EXISTS(SELECT 1 FROM reporting.access_log WHERE tenant_id=t AND id=l AND actor_id=m AND outcome='ALLOWED') THEN RAISE EXCEPTION 'Final integrity assertion failed'; END IF;
 RAISE NOTICE 'VERIFIED: Report execution, artifact, dashboard widget and access log preserved';
 RAISE NOTICE 'SUCCESS: All 34 reporting integrity tests passed';
END $$;
ROLLBACK;
