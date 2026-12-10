DO $$
DECLARE f oid := 'finance.validate_affected_financial_totals(uuid,uuid[],uuid[],uuid[])'::regprocedure;
BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_proc WHERE oid=f AND proowner='etutor_financial_guard_owner'::regrole AND provolatile='v' AND NOT prosecdef AND proconfig @> ARRAY['search_path=pg_catalog']) THEN RAISE EXCEPTION 'V040 validator metadata changed'; END IF;
 IF EXISTS (SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE p.oid=f AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN RAISE EXCEPTION 'V040 public execution'; END IF;
 RAISE NOTICE 'PASS: DB-T898 validator metadata and privileges preserved';
 PERFORM finance.validate_affected_financial_totals(NULL,ARRAY[]::uuid[],ARRAY[]::uuid[],ARRAY[]::uuid[]);
 RAISE NOTICE 'PASS: DB-T899 empty affected arrays accepted';
 PERFORM finance.validate_affected_financial_totals(NULL,NULL,NULL,NULL);
 RAISE NOTICE 'PASS: DB-T900 null affected arrays accepted';
END $$;
