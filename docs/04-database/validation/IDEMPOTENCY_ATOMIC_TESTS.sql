BEGIN;
DO $$
DECLARE t uuid:=gen_random_uuid(); a uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); e uuid:=gen_random_uuid(); h bytea:=decode(repeat('ab',32),'hex');
BEGIN
 INSERT INTO platform.tenant(id,slug,display_name,status) VALUES(t,'atomic-'||t,'Atomic fixture','ACTIVE');
 INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES(t,a,'test','actor','ACTIVE');
 PERFORM set_config('app.tenant_id',t::text,true);
 BEGIN
  INSERT INTO integration.idempotency_request(tenant_id,actor_id,operation,idempotency_key,request_hash) VALUES(t,a,'BRANCH_CREATE','K',h);
  INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES(t,b,'ATOMIC','Atomic','ACTIVE');
  INSERT INTO integration.outbox(tenant_id,event_id,aggregate_id,aggregate_version,event_type,schema_version,payload) VALUES(t,e,b,1,'BranchCreated',1,'{}');
  UPDATE integration.idempotency_request SET status='COMPLETED',resource_id=b,response_status=201,completed_at=now() WHERE tenant_id=t AND actor_id=a AND operation='BRANCH_CREATE' AND idempotency_key='K';
  RAISE EXCEPTION 'Injected rollback' USING ERRCODE='P1234';
 EXCEPTION WHEN SQLSTATE 'P1234' THEN NULL;
 END;
 IF EXISTS(SELECT 1 FROM integration.idempotency_request WHERE tenant_id=t) THEN RAISE EXCEPTION 'Claim survived rollback'; END IF;
 RAISE NOTICE 'PASS: DB-T854 claim rolled back';
 IF EXISTS(SELECT 1 FROM institution.branch WHERE tenant_id=t) THEN RAISE EXCEPTION 'Business mutation survived rollback'; END IF;
 RAISE NOTICE 'PASS: DB-T855 business mutation rolled back';
 IF EXISTS(SELECT 1 FROM integration.outbox WHERE tenant_id=t) THEN RAISE EXCEPTION 'Event survived rollback'; END IF;
 RAISE NOTICE 'PASS: DB-T856 outbox rolled back';
 INSERT INTO integration.idempotency_request(tenant_id,actor_id,operation,idempotency_key,request_hash) VALUES(t,a,'BRANCH_CREATE','K',h) ON CONFLICT DO NOTHING;
 IF NOT FOUND THEN RAISE EXCEPTION 'Retry claim failed'; END IF;
 INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES(t,b,'ATOMIC','Atomic','ACTIVE');
 INSERT INTO integration.outbox(tenant_id,event_id,aggregate_id,aggregate_version,event_type,schema_version,payload) VALUES(t,e,b,1,'BranchCreated',1,'{}');
 UPDATE integration.idempotency_request SET status='COMPLETED',resource_id=b,response_status=201,completed_at=now() WHERE tenant_id=t AND actor_id=a AND operation='BRANCH_CREATE' AND idempotency_key='K';
 RAISE NOTICE 'PASS: DB-T857 retry succeeds';
 INSERT INTO integration.idempotency_request(tenant_id,actor_id,operation,idempotency_key,request_hash) VALUES(t,a,'BRANCH_CREATE','K',h) ON CONFLICT DO NOTHING;
 IF FOUND THEN RAISE EXCEPTION 'Duplicate claimed'; END IF;
 RAISE NOTICE 'PASS: DB-T858 duplicate claim no-op';
 IF NOT EXISTS(SELECT 1 FROM integration.idempotency_request WHERE tenant_id=t AND actor_id=a AND operation='BRANCH_CREATE' AND idempotency_key='K' AND request_hash=h AND status='COMPLETED' AND resource_id=b AND response_status=201) THEN RAISE EXCEPTION 'Replay metadata missing'; END IF;
 RAISE NOTICE 'PASS: DB-T859 replay metadata preserved';
END $$;
ROLLBACK;
