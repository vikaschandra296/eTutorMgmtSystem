BEGIN;
DO $$
DECLARE
 t uuid := gen_random_uuid(); m uuid := gen_random_uuid(); b uuid := gen_random_uuid();
 tpl uuid := gen_random_uuid(); a uuid := gen_random_uuid(); c uuid := gen_random_uuid(); d uuid := gen_random_uuid();
 n integer; x record; actual text;
BEGIN
 SELECT count(*) INTO n FROM pg_indexes WHERE schemaname='communication' AND indexname IN ('communication_pending_delivery','communication_member_inbox','communication_campaign_schedule');
 IF n<>3 THEN RAISE EXCEPTION 'Expected 3 indexes, found %',n; END IF;
 RAISE NOTICE 'STRUCTURE: Communication critical indexes = %',n;
 INSERT INTO platform.tenant(id,slug,display_name,status) VALUES(t,'test-'||t,'Communication Test','ACTIVE');
 INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES(t,b,'MAIN','Main','ACTIVE');
 INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES(t,m,'test','communication-user','ACTIVE');
 -- Each negative case must fail with the specified SQLSTATE.
 FOR x IN SELECT * FROM (VALUES
 (313,'Valid notification template','00000',format('INSERT INTO communication.template(tenant_id,id,code,revision,channel,body,status) VALUES(%L,%L,''NOTICE'',1,''EMAIL'',''Test body'',''PUBLISHED'')',t,tpl)),
 (314,'Duplicate template revision rejected','23505',format('INSERT INTO communication.template(tenant_id,id,code,revision,channel,body,status) VALUES(%L,gen_random_uuid(),''NOTICE'',1,''EMAIL'',''Test body'',''DRAFT'')',t)),
 (315,'Zero template revision rejected','23514',format('UPDATE communication.template SET revision=0 WHERE tenant_id=%L AND id=%L',t,tpl)),
 (316,'Invalid channel rejected','23514',format('UPDATE communication.template SET channel=''INVALID'' WHERE tenant_id=%L AND id=%L',t,tpl)),
 (317,'Empty template body rejected','23514',format('UPDATE communication.template SET body='' '' WHERE tenant_id=%L AND id=%L',t,tpl)),
 (318,'Valid localized template','00000',format('INSERT INTO communication.template(tenant_id,id,code,revision,channel,locale,body,status) VALUES(%L,gen_random_uuid(),''NOTICE'',1,''EMAIL'',''ta-IN'',''Localized body'',''DRAFT'')',t)),
 (319,'Valid announcement','00000',format('INSERT INTO communication.announcement(tenant_id,id,branch_id,title,body,created_by,status) VALUES(%L,%L,%L,''Notice'',''Test notice'',%L,''DRAFT'')',t,a,b,m)),
 (320,'Missing publication timestamp rejected','23514',format('UPDATE communication.announcement SET status=''PUBLISHED'' WHERE tenant_id=%L AND id=%L',t,a)),
 (321,'Invalid expiration rejected','23514',format('UPDATE communication.announcement SET published_at=now(),expires_at=now() WHERE tenant_id=%L AND id=%L',t,a)),
 (322,'Valid announcement publication','00000',format('UPDATE communication.announcement SET status=''PUBLISHED'',published_at=now(),expires_at=now()+interval ''1 day'' WHERE tenant_id=%L AND id=%L',t,a)),
 (323,'Valid announcement recipient','00000',format('INSERT INTO communication.announcement_recipient VALUES(%L,%L,%L,NULL)',t,a,m)),
 (324,'Duplicate announcement recipient rejected','23505',format('INSERT INTO communication.announcement_recipient VALUES(%L,%L,%L,NULL)',t,a,m)),
 (325,'Valid read tracking','00000',format('UPDATE communication.announcement_recipient SET read_at=now() WHERE tenant_id=%L AND announcement_id=%L AND membership_id=%L',t,a,m)),
 (326,'Valid communication preference','00000',format('INSERT INTO communication.preference(tenant_id,membership_id,channel,topic) VALUES(%L,%L,''EMAIL'',''GENERAL'')',t,m)),
 (327,'Default disabled preference verified','00000',format('DO $q$ BEGIN IF NOT EXISTS(SELECT 1 FROM communication.preference WHERE tenant_id=%L AND membership_id=%L AND channel=''EMAIL'' AND topic=''GENERAL'' AND NOT enabled) THEN RAISE EXCEPTION ''Preference default incorrect''; END IF; END $q$',t,m)),
 (328,'Duplicate preference rejected','23505',format('INSERT INTO communication.preference(tenant_id,membership_id,channel,topic) VALUES(%L,%L,''EMAIL'',''GENERAL'')',t,m)),
 (329,'Valid campaign','00000',format('INSERT INTO communication.campaign(tenant_id,id,branch_id,template_id,channel,topic,created_by,idempotency_key,scheduled_at,status) VALUES(%L,%L,%L,%L,''EMAIL'',''GENERAL'',%L,''C1'',now(),''DRAFT'')',t,c,b,tpl,m)),
 (330,'Duplicate campaign key rejected','23505',format('INSERT INTO communication.campaign(tenant_id,id,template_id,channel,topic,created_by,idempotency_key,scheduled_at,status) VALUES(%L,gen_random_uuid(),%L,''EMAIL'',''GENERAL'',%L,''C1'',now(),''DRAFT'')',t,tpl,m)),
 (331,'Template channel mismatch rejected','23503',format('UPDATE communication.campaign SET channel=''SMS'' WHERE tenant_id=%L AND id=%L',t,c)),
 (332,'Valid recipient delivery','00000',format('INSERT INTO communication.delivery(tenant_id,id,campaign_id,membership_id,channel,status) VALUES(%L,%L,%L,%L,''EMAIL'',''PENDING'')',t,d,c,m)),
 (333,'Duplicate recipient delivery rejected','23505',format('INSERT INTO communication.delivery(tenant_id,id,campaign_id,membership_id,channel,status) VALUES(%L,gen_random_uuid(),%L,%L,''EMAIL'',''PENDING'')',t,c,m)),
 (334,'Delivery channel mismatch rejected','23503',format('UPDATE communication.delivery SET channel=''SMS'' WHERE tenant_id=%L AND id=%L',t,d)),
 (335,'Missing delivered timestamp rejected','23514',format('UPDATE communication.delivery SET status=''DELIVERED'' WHERE tenant_id=%L AND id=%L',t,d)),
 (336,'Valid delivery completion','00000',format('UPDATE communication.delivery SET status=''DELIVERED'',delivered_at=now() WHERE tenant_id=%L AND id=%L',t,d)),
 (337,'Valid provider attempt','00000',format('INSERT INTO communication.delivery_attempt(tenant_id,delivery_id,attempt_no,provider,provider_account,provider_reference,outcome) VALUES(%L,%L,1,''TEST'',''MAIN'',''REF1'',''ACCEPTED'')',t,d)),
 (338,'Zero attempt number rejected','23514',format('UPDATE communication.delivery_attempt SET attempt_no=0 WHERE tenant_id=%L AND delivery_id=%L',t,d)),
 (339,'Duplicate attempt number rejected','23505',format('INSERT INTO communication.delivery_attempt(tenant_id,delivery_id,attempt_no,provider,provider_account,outcome) VALUES(%L,%L,1,''TEST'',''MAIN'',''UNKNOWN'')',t,d)),
 (340,'Missing accepted provider reference rejected','23514',format('UPDATE communication.delivery_attempt SET provider_reference=NULL WHERE tenant_id=%L AND delivery_id=%L',t,d)),
 (341,'Duplicate provider transaction rejected','23505',format('INSERT INTO communication.delivery_attempt(tenant_id,delivery_id,attempt_no,provider,provider_account,provider_reference,outcome) VALUES(%L,%L,2,''TEST'',''MAIN'',''REF1'',''ACCEPTED'')',t,d)),
 (342,'Valid provider callback','00000',format('INSERT INTO communication.provider_event(tenant_id,id,provider,provider_account,external_event_id,delivery_id,event_kind) VALUES(%L,gen_random_uuid(),''TEST'',''MAIN'',''E1'',%L,''DELIVERED'')',t,d)),
 (343,'Duplicate provider callback rejected','23505',format('INSERT INTO communication.provider_event(tenant_id,id,provider,provider_account,external_event_id,delivery_id,event_kind) VALUES(%L,gen_random_uuid(),''TEST'',''MAIN'',''E1'',%L,''DELIVERED'')',t,d)),
 (344,'Invalid provider event type rejected','23514',format('UPDATE communication.provider_event SET event_kind=''INVALID'' WHERE tenant_id=%L AND delivery_id=%L',t,d))
 ) AS cases(id,label,expected,stmt) ORDER BY id LOOP
 actual:='00000';
 BEGIN
 EXECUTE x.stmt;
 EXCEPTION WHEN OTHERS THEN
 GET STACKED DIAGNOSTICS actual=RETURNED_SQLSTATE;
 END;
 IF actual<>x.expected THEN RAISE EXCEPTION 'FAIL: DB-T% % expected %, got %',x.id,x.label,x.expected,actual; END IF;
 RAISE NOTICE 'PASS: DB-T% %',x.id,x.label;
 END LOOP;
 IF NOT EXISTS(SELECT 1 FROM communication.delivery WHERE tenant_id=t AND id=d AND status='DELIVERED' AND delivered_at IS NOT NULL) OR NOT EXISTS(SELECT 1 FROM communication.announcement_recipient WHERE tenant_id=t AND announcement_id=a AND membership_id=m AND read_at IS NOT NULL) THEN RAISE EXCEPTION 'Final integrity assertion failed'; END IF;
 RAISE NOTICE 'VERIFIED: Delivery completion and announcement read tracking preserved';
 RAISE NOTICE 'SUCCESS: All 32 communication integrity tests passed';
END $$;
ROLLBACK;
