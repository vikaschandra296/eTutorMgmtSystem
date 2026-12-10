BEGIN;
CREATE ROLE etutor_subscription_probe NOLOGIN NOSUPERUSER NOBYPASSRLS;
GRANT USAGE ON SCHEMA platform TO etutor_subscription_probe;
GRANT SELECT ON platform.subscription,platform.entitlement TO etutor_subscription_probe;
INSERT INTO platform.tenant(id,slug,display_name,status) VALUES
('91000000-0000-4000-8000-000000000001','subscription-probe-a','A','PROVISIONING'),
('91000000-0000-4000-8000-000000000002','subscription-probe-b','B','ACTIVE');
DO $$
DECLARE a uuid := '91000000-0000-4000-8000-000000000001'; b uuid := '91000000-0000-4000-8000-000000000002';
BEGIN
 UPDATE platform.tenant SET status='ACTIVE' WHERE id=a;
 IF NOT FOUND THEN RAISE EXCEPTION 'Activation missing'; END IF;
 RAISE NOTICE 'PASS: DB-T901 tenant activation storage';
 BEGIN UPDATE platform.tenant SET status='INVALID' WHERE id=a; RAISE EXCEPTION 'Invalid status accepted'; EXCEPTION WHEN check_violation THEN NULL; END;
 RAISE NOTICE 'PASS: DB-T902 invalid tenant status rejected';
 INSERT INTO platform.subscription VALUES(a,gen_random_uuid(),'BASIC','2027-01-01 UTC','2027-02-01 UTC'),(a,gen_random_uuid(),'PRO','2027-02-01 UTC',NULL),(b,gen_random_uuid(),'PRO','2027-02-01 UTC',NULL);
 RAISE NOTICE 'PASS: DB-T903 adjacent subscriptions and independent tenants';
 BEGIN INSERT INTO platform.subscription VALUES(a,gen_random_uuid(),'BASIC','2027-01-15 UTC','2027-02-15 UTC'); RAISE EXCEPTION 'Overlap accepted'; EXCEPTION WHEN exclusion_violation THEN NULL; END;
 RAISE NOTICE 'PASS: DB-T904 subscription overlap rejected';
 BEGIN INSERT INTO platform.subscription VALUES(a,gen_random_uuid(),'PRO','2027-03-01 UTC',NULL); RAISE EXCEPTION 'Open overlap accepted'; EXCEPTION WHEN exclusion_violation THEN NULL; END;
 RAISE NOTICE 'PASS: DB-T905 open subscription overlap rejected';
 INSERT INTO platform.entitlement VALUES(a,gen_random_uuid(),'M01','2027-01-01 UTC','2027-02-01 UTC'),(a,gen_random_uuid(),'M01','2027-02-01 UTC',NULL),(a,gen_random_uuid(),'M02','2027-02-01 UTC',NULL),(b,gen_random_uuid(),'M01','2027-02-01 UTC',NULL);
 RAISE NOTICE 'PASS: DB-T906 entitlement adjacency and module independence';
 BEGIN INSERT INTO platform.entitlement VALUES(a,gen_random_uuid(),'M01','2027-01-15 UTC','2027-02-15 UTC'); RAISE EXCEPTION 'Overlap accepted'; EXCEPTION WHEN exclusion_violation THEN NULL; END;
 RAISE NOTICE 'PASS: DB-T907 entitlement overlap rejected';
 BEGIN INSERT INTO platform.entitlement VALUES(a,gen_random_uuid(),'M41','2027-01-01 UTC',NULL); RAISE EXCEPTION 'Invalid module accepted'; EXCEPTION WHEN check_violation THEN NULL; END;
 RAISE NOTICE 'PASS: DB-T908 invalid module rejected';
END $$;
SET LOCAL ROLE etutor_subscription_probe;
DO $$
BEGIN
 PERFORM set_config('app.tenant_id','',true);
 IF EXISTS(SELECT 1 FROM platform.subscription) OR EXISTS(SELECT 1 FROM platform.entitlement) THEN RAISE EXCEPTION 'Missing context leaked'; END IF;
 RAISE NOTICE 'PASS: DB-T909 subscription and entitlement missing context';
 PERFORM set_config('app.tenant_id','91000000-0000-4000-8000-000000000001',true);
 IF (SELECT count(*) FROM platform.subscription)<>2 OR (SELECT count(*) FROM platform.entitlement)<>3 OR EXISTS(SELECT 1 FROM platform.subscription WHERE tenant_id<>'91000000-0000-4000-8000-000000000001') OR EXISTS(SELECT 1 FROM platform.entitlement WHERE tenant_id<>'91000000-0000-4000-8000-000000000001') THEN RAISE EXCEPTION 'Tenant isolation failed'; END IF;
 RAISE NOTICE 'PASS: DB-T910 subscription and entitlement tenant isolation';
 IF has_table_privilege(current_user,'platform.tenant','SELECT') OR has_table_privilege(current_user,'platform.subscription','INSERT') OR has_table_privilege(current_user,'platform.entitlement','UPDATE') THEN RAISE EXCEPTION 'Unexpected probe privileges'; END IF;
 RAISE NOTICE 'PASS: DB-T911 read-only probe privilege boundary';
END $$;
RESET ROLE;
ROLLBACK;
