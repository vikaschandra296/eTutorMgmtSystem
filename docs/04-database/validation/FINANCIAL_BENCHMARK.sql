-- Disposable CI database only. Timings include trigger execution, not network or commit.
BEGIN;
DO $$
DECLARE t uuid:='00000000-0000-4000-8000-000000000032'; a uuid; d uuid; p uuid; n integer; started timestamptz; elapsed numeric; sample integer; samples numeric[];
BEGIN
 PERFORM set_config('app.tenant_id',t::text,true);
 SELECT account_id,id INTO STRICT a,d FROM finance.demand WHERE tenant_id=t;
 SELECT id INTO STRICT p FROM finance.payment WHERE tenant_id=t AND idempotency_key='P1';
 FOR n IN SELECT unnest(ARRAY[100,500,1000]) LOOP
  INSERT INTO finance.payment(tenant_id,id,account_id,currency,amount,idempotency_key,provider,provider_account,status)
  SELECT t,gen_random_uuid(),a,'INR',1000,'BENCH-'||i,'TEST','A','SETTLED'
  FROM generate_series(1,n) i ON CONFLICT(tenant_id,idempotency_key) DO NOTHING;
  ANALYZE finance.payment;
  ANALYZE finance.allocation;
  samples:=ARRAY[]::numeric[];
  FOR sample IN 1..30 LOOP
   started:=clock_timestamp();
   UPDATE finance.allocation SET amount=CASE WHEN amount=800 THEN 801 ELSE 800 END WHERE tenant_id=t AND payment_id=p AND demand_id=d;
   IF NOT FOUND THEN RAISE EXCEPTION 'Benchmark allocation missing'; END IF;
   elapsed:=extract(epoch FROM clock_timestamp()-started)*1000;
   samples:=array_append(samples,elapsed);
  END LOOP;
  RAISE NOTICE 'BENCH: payments=% samples=30 p50_ms=% p95_ms=% max_ms=%',n+2,
   (SELECT round(percentile_cont(0.5) WITHIN GROUP(ORDER BY v)::numeric,3) FROM unnest(samples) v),
   (SELECT round(percentile_cont(0.95) WITHIN GROUP(ORDER BY v)::numeric,3) FROM unnest(samples) v),
   (SELECT round(max(v),3) FROM unnest(samples) v);
 END LOOP;
END $$;
-- Inspect representative aggregate access paths with the largest fixture still present.
EXPLAIN (ANALYZE, BUFFERS) SELECT p.id, (SELECT coalesce(sum(a.amount),0) FROM finance.allocation a WHERE a.tenant_id=p.tenant_id AND a.payment_id=p.id), (SELECT coalesce(sum(r.amount),0) FROM finance.refund_request r WHERE r.tenant_id=p.tenant_id AND r.payment_id=p.id AND r.status IN ('REQUESTED','APPROVED','SETTLED')) FROM finance.payment p WHERE p.tenant_id='00000000-0000-4000-8000-000000000032';
EXPLAIN (ANALYZE, BUFFERS) SELECT d.id, (SELECT coalesce(sum(a.amount),0) FROM finance.allocation a WHERE a.tenant_id=d.tenant_id AND a.demand_id=d.id), (SELECT coalesce(sum(c.amount),0) FROM finance.scholarship_fee_credit c WHERE c.tenant_id=d.tenant_id AND c.demand_id=d.id) FROM finance.demand d WHERE d.tenant_id='00000000-0000-4000-8000-000000000032';
ROLLBACK;
