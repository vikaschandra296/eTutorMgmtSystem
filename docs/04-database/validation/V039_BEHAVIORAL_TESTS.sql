DO $$
DECLARE idx oid := to_regclass('finance.scholarship_credit_tenant_demand_idx');
BEGIN
 IF idx IS NULL THEN RAISE EXCEPTION 'V039 index missing'; END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_index i JOIN pg_class c ON c.oid=i.indexrelid JOIN pg_am a ON a.oid=c.relam WHERE i.indexrelid=idx AND i.indrelid='finance.scholarship_fee_credit'::regclass AND i.indisvalid AND i.indisready AND a.amname='btree') THEN RAISE EXCEPTION 'V039 index invalid'; END IF;
 RAISE NOTICE 'PASS: DB-T895 scholarship credit index valid and ready';
 IF NOT EXISTS (SELECT 1 FROM pg_index i WHERE i.indexrelid=idx AND i.indnkeyatts=2 AND i.indnatts=2 AND pg_get_indexdef(idx,1,true)='tenant_id' AND pg_get_indexdef(idx,2,true)='demand_id') THEN RAISE EXCEPTION 'V039 incorrect key order'; END IF;
 RAISE NOTICE 'PASS: DB-T896 scholarship credit index key order';
 IF NOT EXISTS (SELECT 1 FROM pg_index i WHERE i.indexrelid=idx AND NOT i.indisunique AND i.indpred IS NULL AND i.indexprs IS NULL) THEN RAISE EXCEPTION 'V039 incorrect index semantics'; END IF;
 RAISE NOTICE 'PASS: DB-T897 scholarship credit index nonunique and unconditional';
END $$;
