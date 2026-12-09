DO $$
DECLARE idx oid := to_regclass('finance.allocation_tenant_demand_idx');
BEGIN
 IF idx IS NULL THEN RAISE EXCEPTION 'V037 index missing'; END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_index i JOIN pg_class c ON c.oid=i.indexrelid JOIN pg_am a ON a.oid=c.relam WHERE i.indexrelid=idx AND i.indrelid='finance.allocation'::regclass AND i.indisvalid AND i.indisready AND a.amname='btree') THEN RAISE EXCEPTION 'V037 index invalid'; END IF;
 RAISE NOTICE 'PASS: DB-T878 allocation index valid and ready';
 IF NOT EXISTS (SELECT 1 FROM pg_index i WHERE i.indexrelid=idx AND i.indnkeyatts=2 AND i.indnatts=2 AND pg_get_indexdef(idx,1,true)='tenant_id' AND pg_get_indexdef(idx,2,true)='demand_id') THEN RAISE EXCEPTION 'V037 incorrect key order'; END IF;
 RAISE NOTICE 'PASS: DB-T879 allocation index key order';
 IF NOT EXISTS (SELECT 1 FROM pg_index i WHERE i.indexrelid=idx AND NOT i.indisunique AND i.indpred IS NULL AND i.indexprs IS NULL) THEN RAISE EXCEPTION 'V037 incorrect index semantics'; END IF;
 RAISE NOTICE 'PASS: DB-T880 allocation index nonunique and unconditional';
END $$;
