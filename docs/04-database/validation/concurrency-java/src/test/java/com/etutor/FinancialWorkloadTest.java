package com.etutor;

import org.junit.jupiter.api.Test;
import java.sql.*;
import java.util.*;
import java.util.concurrent.*;
import static org.junit.jupiter.api.Assertions.*;

class FinancialWorkloadTest {
    private static final String TENANT = "00000000-0000-4000-8000-000000000032";
    private Connection connect() throws SQLException {
        return DriverManager.getConnection("jdbc:postgresql://" + System.getenv("PGHOST") + ":" +
            System.getenv("PGPORT") + "/" + System.getenv("PGDATABASE"),
            System.getenv("PGUSER"), System.getenv("PGPASSWORD"));
    }

    private static final boolean EXTENDED = "true".equals(System.getenv("ETUTOR_EXTENDED_SCALE"));
    record Target(String tenant, String payment) {}

    @Test void independentUpdates() throws Exception {
        List<Target> same = new ArrayList<>(), separate = new ArrayList<>();
        try (var c=connect(); var q=c.createStatement()) {
            for (int i=0;i<8;i++) {
                same.add(fixture(q, i==0 ? null : same.getFirst().tenant(), i));
                separate.add(fixture(q,null,i));
            }
        }
        runWorkload("same_tenant",same);
        runWorkload("different_tenants",separate);
        String role="workload_"+UUID.randomUUID().toString().replace("-","");
        try(var c=connect();var q=c.createStatement()) {
            q.execute("CREATE ROLE "+role+" NOLOGIN NOSUPERUSER NOBYPASSRLS");
            try {
                q.execute("GRANT USAGE ON SCHEMA finance TO "+role);
                q.execute("GRANT SELECT ON finance.allocation TO "+role);
                q.execute("GRANT UPDATE(amount) ON finance.allocation TO "+role);
                runWorkload("restricted_same_tenant",same,role,1000);
                runWorkload("restricted_different_tenants",separate,role,1000);
                populate(same,separate,0,100);
                profile(same.getFirst(),100);
                profileTargeted(same.getFirst(),100);
                runWorkload("populated_same_tenant",same,role,100);
                runWorkload("populated_different_tenants",separate,role,100);
                int size=EXTENDED?10000:1000;
                long seedStart=System.nanoTime();
                populate(same,separate,100,size);
                populateBenefits(same,separate,size);
                System.out.printf(Locale.ROOT,"FIXTURE: accounts_per_tenant=%d tenants=9 seconds=%.3f%n",size,(System.nanoTime()-seedStart)/1e9);
                System.out.println("CREDIT_INDEX_PHASE: permanent_v039");
                profile(same.getFirst(),size);
                profileTargeted(same.getFirst(),size);
                runWorkload("medium_same_tenant",same,role,100);
                runWorkload("medium_different_tenants",separate,role,100);
                for(String table:List.of("refund_request","scholarship_fee_credit")) {
                    q.execute("GRANT SELECT ON finance."+table+" TO "+role);
                    q.execute("GRANT UPDATE(amount) ON finance."+table+" TO "+role);
                    runWorkload(table+"_same_tenant",same,role,100,table);
                    runWorkload(table+"_different_tenants",separate,role,100,table);
                }
                mixedWorkload("mixed_shared_records",Collections.nCopies(EXTENDED?16:8,same.getFirst()),role);
                mixedWorkload("mixed_same_tenant",same,role);
                mixedWorkload("mixed_different_tenants",separate,role);
                q.execute("GRANT INSERT, DELETE ON finance.scholarship_fee_credit TO "+role);
                creditChurn(same.getFirst(),role,"permanent_v039");
            } finally {
                q.execute("DROP OWNED BY "+role);
                q.execute("DROP ROLE "+role);
            }
        }
    }

    // Each transaction mutates one financial row twice; rejected attempts must roll back both changes.
    private void mixedWorkload(String scenario,List<Target> targets,String role) throws Exception {
        String[] tables={"allocation","refund_request","scholarship_fee_credit"};
        int[] amounts={800,100,400};
        for(int workers:EXTENDED?new int[]{1,2,4,8,16}:new int[]{1,2,4,8}) {
            var ready=new CountDownLatch(workers);
            var start=new CountDownLatch(1);
            var done=new CountDownLatch(workers);
            List<Future<List<Double>>> futures=new ArrayList<>();
            long lockSamples=0,activeSamples=0;
            try(var pool=Executors.newVirtualThreadPerTaskExecutor()) {
                for(int w=0;w<workers;w++) {
                    final int worker=w;
                    futures.add(pool.submit(()->{
                        List<Double> samples=new ArrayList<>();
                        try(var c=connect();var q=c.createStatement()) {
                            q.execute("SET ROLE "+role);
                            q.execute("SET statement_timeout='15s'");
                            try(var rs=q.executeQuery("SELECT current_user,rolsuper,rolbypassrls FROM pg_roles WHERE rolname=current_user")) {
                                assertTrue(rs.next()); assertEquals(role,rs.getString(1));
                                assertFalse(rs.getBoolean(2)); assertFalse(rs.getBoolean(3));
                            }
                            c.setAutoCommit(false);
                            Target target=targets.get(worker%targets.size());
                            ready.countDown();
                            assertTrue(start.await(30,TimeUnit.SECONDS));
                            for(int i=0;i<120;i++) {
                                int op=(worker+i)%3;
                                String predicate="tenant_id='"+target.tenant()+"' AND "+(op==2?"demand_id=(SELECT demand_id FROM finance.allocation WHERE tenant_id='"+target.tenant()+"' AND payment_id='"+target.payment()+"')":"payment_id='"+target.payment()+"'");
                                String update="UPDATE finance."+tables[op]+" SET amount=";
                                long began=System.nanoTime();
                                boolean reject=i%10==0;
                                try {
                                    q.execute("SELECT set_config('app.tenant_id','"+target.tenant()+"',true)");
                                    assertEquals(1,q.executeUpdate(update+(amounts[op]+1)+" WHERE "+predicate));
                                    if(reject) {
                                        SQLException ex=assertThrows(SQLException.class,()->q.executeUpdate(update+"100000 WHERE "+predicate));
                                        assertEquals("23514",ex.getSQLState());
                                        c.rollback();
                                    } else {
                                        assertEquals(1,q.executeUpdate(update+amounts[op]+" WHERE "+predicate));
                                        c.commit();
                                        samples.add((System.nanoTime()-began)/1_000_000.0);
                                    }
                                } catch(Exception | AssertionError ex) { c.rollback(); throw ex; }
                            }
                        } finally { done.countDown(); }
                        return samples;
                    }));
                }
                boolean allReady=ready.await(30,TimeUnit.SECONDS);
                long began=System.nanoTime();
                start.countDown();
                assertTrue(allReady);
                try(var observer=connect();var q=observer.createStatement()) {
                    long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(180);
                    while(!done.await(50,TimeUnit.MILLISECONDS)) {
                        assertTrue(System.nanoTime()<deadline,"mixed workload deadline");
                        try(var rs=q.executeQuery("SELECT count(*) FILTER (WHERE wait_event_type='Lock'),count(*) FROM pg_stat_activity WHERE datname=current_database() AND pid<>pg_backend_pid() AND state='active'")) {
                            assertTrue(rs.next()); lockSamples+=rs.getLong(1); activeSamples+=rs.getLong(2);
                        }
                    }
                }
                List<Double> samples=new ArrayList<>();
                for(var future:futures) samples.addAll(future.get(30,TimeUnit.SECONDS));
                double seconds=(System.nanoTime()-began)/1_000_000_000.0;
                Collections.sort(samples);
                assertEquals(workers*108,samples.size());
                System.out.printf(Locale.ROOT,"MIXED: scenario=%s workers=%d commits=%d rejected=%d p50_ms=%.3f p95_ms=%.3f p99_ms=%.3f commits_per_second=%.3f lock_samples=%d active_samples=%d%n",scenario,workers,samples.size(),workers*12,samples.get((int)Math.ceil(samples.size()*.5)-1),samples.get((int)Math.ceil(samples.size()*.95)-1),samples.get((int)Math.ceil(samples.size()*.99)-1),samples.size()/seconds,lockSamples,activeSamples);
            }
            for(Target target:new HashSet<>(targets)) try(var c=connect();var q=c.createStatement()) {
                q.execute("SET ROLE "+role);
                c.setAutoCommit(false);
                q.execute("SELECT set_config('app.tenant_id','"+target.tenant()+"',true)");
                for(int op=0;op<3;op++) {
                    String predicate="tenant_id='"+target.tenant()+"' AND "+(op==2?"demand_id=(SELECT demand_id FROM finance.allocation WHERE tenant_id='"+target.tenant()+"' AND payment_id='"+target.payment()+"')":"payment_id='"+target.payment()+"'");
                    try(var rs=q.executeQuery("SELECT count(*),min(amount),max(amount) FROM finance."+tables[op]+" WHERE "+predicate)) {
                        assertTrue(rs.next()); assertEquals(1,rs.getInt(1)); assertEquals(amounts[op],rs.getInt(2)); assertEquals(amounts[op],rs.getInt(3));
                    }
                }
                c.rollback();
            }
            for(String tenant:targets.stream().map(Target::tenant).distinct().toList()) try(var c=connect();var q=c.createStatement()) {
                q.execute("SET ROLE etutor_financial_guard_owner");
                c.setAutoCommit(false);
                q.execute("SELECT set_config('app.tenant_id','"+tenant+"',true)");
                q.execute("SELECT finance.validate_financial_totals('"+tenant+"'::uuid)");
                c.rollback();
            }
            System.out.printf("MIXED_RECONCILED: scenario=%s workers=%d%n",scenario,workers);
        }
    }

    private void creditChurn(Target target,String role,String phase) throws SQLException {
        try(var c=connect();var q=c.createStatement()) {
            q.execute("SET ROLE "+role);
            q.execute("SET statement_timeout='15s'");
            c.setAutoCommit(false);
            String predicate="tenant_id='"+target.tenant()+"' AND demand_id=(SELECT demand_id FROM finance.allocation WHERE tenant_id='"+target.tenant()+"' AND payment_id='"+target.payment()+"')";
            List<Double> samples=new ArrayList<>();
            for(int i=0;i<400;i++) {
                long began=System.nanoTime();
                q.execute("SELECT set_config('app.tenant_id','"+target.tenant()+"',true)");
                assertEquals(1,q.executeUpdate("WITH removed AS (DELETE FROM finance.scholarship_fee_credit WHERE "+predicate+" RETURNING tenant_id,disbursement_id,enrollment_id,currency,account_id,demand_id,amount) INSERT INTO finance.scholarship_fee_credit(tenant_id,disbursement_id,enrollment_id,currency,account_id,demand_id,amount) SELECT * FROM removed"));
                c.commit();
                samples.add((System.nanoTime()-began)/1_000_000.0);
            }
            Collections.sort(samples);
            System.out.printf(Locale.ROOT,"CREDIT_CHURN: phase=%s commits=%d p50_ms=%.3f p95_ms=%.3f%n",phase,samples.size(),samples.get(199),samples.get(379));
            q.execute("SELECT set_config('app.tenant_id','"+target.tenant()+"',true)");
            try(var rs=q.executeQuery("SELECT count(*),min(amount) FROM finance.scholarship_fee_credit WHERE "+predicate)) {
                assertTrue(rs.next()); assertEquals(1,rs.getInt(1)); assertEquals(400,rs.getInt(2));
            }
            c.rollback();
        }
    }

    private void populate(List<Target> same,List<Target> separate,int previous,int size) throws SQLException {
                // Populate the same number of financial accounts per tenant in both scenarios.
                // Keep measured targets unchanged; background allocations are independently valid.
                try(var seed=connect();var stmt=seed.createStatement()) {
                    Set<String> tenants=new HashSet<>();
                    same.forEach(t->tenants.add(t.tenant()));
                    separate.forEach(t->tenants.add(t.tenant()));
                    for(String tenant:tenants) {
                        int existing=previous==0?(tenant.equals(same.getFirst().tenant())?8:1):previous;
                        seed.setAutoCommit(false);
                        if(EXTENDED && size>1000) {
                            for(int i=existing;i<size;i+=1000) {
                                int end=Math.min(size,i+1000);
                                long start=System.nanoTime();
                                bulkFixture(stmt,tenant,1000+i,1000+end);
                                seed.commit();
                                System.out.printf(Locale.ROOT,"SEED_PROGRESS: tenant=%s accounts=%d/%d seconds=%.3f%n",tenant,end,size,(System.nanoTime()-start)/1e9);
                            }
                        } else {
                        for(int i=existing;i<size;i++) {
                            fixture(stmt,tenant,1000+i);
                            if((i-existing+1)%250==0) seed.commit();
                        }
                        }
                        seed.commit();
                        stmt.execute("SELECT set_config('app.tenant_id','"+tenant+"',false)");
                        try(var rs=stmt.executeQuery("SELECT count(*) FROM finance.allocation WHERE tenant_id='"+tenant+"'")) {
                            assertTrue(rs.next()); assertEquals(size,rs.getInt(1));
                        }
                    }
                    stmt.execute("ANALYZE finance.payment");
                    stmt.execute("ANALYZE finance.demand");
                    stmt.execute("ANALYZE finance.allocation");
                    seed.commit();
                }

    }

    private void timedBenefit(Statement q,String tenant,String stage,String sql) throws SQLException {
        long start=System.nanoTime();
        System.out.printf("BENEFIT_START: tenant=%s stage=%s%n",tenant,stage);
        // CI-only diagnostic: execute the original DML exactly once, with all triggers active.
        boolean diagnose=EXTENDED && (stage.contains("finance.scholarship_disbursement")
            || stage.contains("finance.scholarship_fee_credit"));
        if(diagnose) {
            q.execute("SET LOCAL auto_explain.log_min_duration = 0");
            q.clearWarnings();
        }
        int rows=q.executeUpdate(sql);
        if(diagnose) {
            boolean planFound=false;
            for(SQLWarning warning=q.getWarnings();warning!=null;warning=warning.getNextWarning()) {
                String message=warning.getMessage();
                System.out.printf("BENEFIT_PLAN: tenant=%s stage=%s %s%n",tenant,stage,message);
                if(message.contains("Trigger") && message.contains("calls=")) planFound=true;
            }
            q.execute("SET LOCAL auto_explain.log_min_duration = -1");
            assertTrue(planFound,"Missing trigger timing diagnostic for "+stage);
        }
        System.out.printf(Locale.ROOT,"BENEFIT_TABLE: tenant=%s stage=%s rows=%d seconds=%.3f%n",tenant,stage,rows,(System.nanoTime()-start)/1e9);
    }

    private void populateBenefits(List<Target> same,List<Target> separate,int size) throws SQLException {
        Set<String> tenants=new HashSet<>();
        same.forEach(t->tenants.add(t.tenant()));
        separate.forEach(t->tenants.add(t.tenant()));
        try(var c=connect();var q=c.createStatement()) {
            c.setAutoCommit(false);
            if(EXTENDED) {
                q.execute("LOAD 'auto_explain'");
                // Candidate experiment only: avoid generic cached plans in this fixture session.
                q.execute("SET plan_cache_mode = force_custom_plan");
                System.out.println("BENEFIT_CANDIDATE: plan_cache_mode=force_custom_plan");
                q.execute("SET auto_explain.log_level = 'notice'");
                q.execute("SET auto_explain.log_analyze = on");
                q.execute("SET auto_explain.log_buffers = on");
                q.execute("SET auto_explain.log_triggers = on");
                q.execute("SET auto_explain.log_timing = on");
                q.execute("SET auto_explain.log_nested_statements = off");
                q.execute("SET auto_explain.log_min_duration = -1");
                q.execute("SET client_min_messages = notice");
            }
            for(String tenant:tenants) {
                q.execute("SELECT set_config('app.tenant_id','"+tenant+"',true)");
                String t="'"+tenant+"'";
                String maker=UUID.randomUUID().toString(), checker=UUID.randomUUID().toString();
                String provider=UUID.randomUUID().toString(), scheme=UUID.randomUUID().toString();
                timedBenefit(q,tenant,"insert_into:iam.membership","INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES("+t+",'"+maker+"','workload','maker','ACTIVE'),("+t+",'"+checker+"','workload','checker','ACTIVE')");
                timedBenefit(q,tenant,"insert_into:finance.scholarship_provider","INSERT INTO finance.scholarship_provider VALUES("+t+",'"+provider+"','GOV','Government','GOVERNMENT')");
                timedBenefit(q,tenant,"insert_into:finance.scholarship_scheme","INSERT INTO finance.scholarship_scheme VALUES("+t+",'"+scheme+"','"+provider+"','MERIT',1,'Merit','{}','ACTIVE')");
                timedBenefit(q,tenant,"insert_into:finance.refund_request","INSERT INTO finance.refund_request(tenant_id,id,payment_id,amount,requested_by,status) SELECT tenant_id,gen_random_uuid(),id,100,'"+maker+"','REQUESTED' FROM finance.payment WHERE tenant_id="+t);
                timedBenefit(q,tenant,"insert_into:finance.scholarship_budget","INSERT INTO finance.scholarship_budget SELECT "+t+",gen_random_uuid(),'"+scheme+"',id,'INR',10000 FROM academic.academic_year WHERE tenant_id="+t);
                timedBenefit(q,tenant,"insert_into:finance.scholarship_application","INSERT INTO finance.scholarship_application(tenant_id,id,scheme_id,enrollment_id,requested_by,status,reviewed_by) SELECT "+t+",gen_random_uuid(),'"+scheme+"',id,'"+maker+"','APPROVED','"+checker+"' FROM student.enrollment WHERE tenant_id="+t);
                timedBenefit(q,tenant,"insert_into:finance.scholarship_award","INSERT INTO finance.scholarship_award SELECT "+t+",gen_random_uuid(),a.id,a.scheme_id,a.enrollment_id,b.id,'INR',1000,'ACTIVE' FROM finance.scholarship_application a JOIN student.enrollment e ON e.tenant_id=a.tenant_id AND e.id=a.enrollment_id JOIN academic.learning_group g ON g.tenant_id=e.tenant_id AND g.id=e.group_id JOIN finance.scholarship_budget b ON b.tenant_id=g.tenant_id AND b.year_id=g.year_id WHERE a.tenant_id="+t);
                timedBenefit(q,tenant,"insert_into:finance.scholarship_disbursement","INSERT INTO finance.scholarship_disbursement(tenant_id,id,award_id,enrollment_id,currency,amount,idempotency_key,method) SELECT "+t+",gen_random_uuid(),id,enrollment_id,'INR',500,id::text,'FEE_CREDIT' FROM finance.scholarship_award WHERE tenant_id="+t);
                timedBenefit(q,tenant,"update:finance.scholarship_disbursement","UPDATE finance.scholarship_disbursement SET status='SETTLED',settled_at=now() WHERE tenant_id="+t);
                timedBenefit(q,tenant,"insert_into:finance.scholarship_fee_credit","INSERT INTO finance.scholarship_fee_credit(tenant_id,disbursement_id,enrollment_id,currency,account_id,demand_id,amount) SELECT "+t+",s.id,s.enrollment_id,'INR',a.id,d.id,400 FROM finance.scholarship_disbursement s JOIN finance.fee_account a ON a.tenant_id=s.tenant_id AND a.enrollment_id=s.enrollment_id JOIN finance.demand d ON d.tenant_id=a.tenant_id AND d.account_id=a.id WHERE s.tenant_id="+t);
                for(String table:List.of("fee_account","demand","payment","allocation","refund_request","scholarship_disbursement","scholarship_fee_credit")) {
                    try(var rs=q.executeQuery("SELECT count(*) FROM finance."+table+" WHERE tenant_id="+t)) { assertTrue(rs.next()); assertEquals(size,rs.getInt(1)); }
                }
                long validationStart=System.nanoTime();
                q.execute("SELECT finance.validate_financial_totals("+t+"::uuid)");
                System.out.printf(Locale.ROOT,"BENEFIT_VALIDATION: tenant=%s seconds=%.3f%n",tenant,(System.nanoTime()-validationStart)/1e9);
                long commitStart=System.nanoTime();
                c.commit();
                System.out.printf(Locale.ROOT,"BENEFIT_COMMIT: tenant=%s seconds=%.3f%n",tenant,(System.nanoTime()-commitStart)/1e9);
                System.out.printf("BENEFIT_PROGRESS: tenant=%s accounts=%d%n",tenant,size);
            }
            for(String table:List.of("refund_request","scholarship_disbursement","scholarship_fee_credit")) q.execute("ANALYZE finance."+table);
            c.commit();
        }
    }

    private void profile(Target target,int size) throws SQLException {
        String[] queries={
            "SELECT 1 FROM finance.payment p CROSS JOIN LATERAL (SELECT coalesce(sum(a.amount),0) AS total FROM finance.allocation a WHERE a.tenant_id=p.tenant_id AND a.payment_id=p.id) a CROSS JOIN LATERAL (SELECT coalesce(sum(r.amount),0) AS total FROM finance.refund_request r WHERE r.tenant_id=p.tenant_id AND r.payment_id=p.id AND r.status IN ('REQUESTED','APPROVED','SETTLED')) r WHERE p.tenant_id=?::uuid AND (a.total+r.total>p.amount OR (p.status<>'SETTLED' AND a.total+r.total>0)) LIMIT 1",
            "SELECT 1 FROM finance.demand d CROSS JOIN LATERAL (SELECT coalesce(sum(a.amount),0) AS total FROM finance.allocation a WHERE a.tenant_id=d.tenant_id AND a.demand_id=d.id) a CROSS JOIN LATERAL (SELECT coalesce(sum(c.amount),0) AS total FROM finance.scholarship_fee_credit c WHERE c.tenant_id=d.tenant_id AND c.demand_id=d.id) c WHERE d.tenant_id=?::uuid AND a.total+c.total>d.amount LIMIT 1",
            "SELECT 1 FROM finance.scholarship_disbursement d CROSS JOIN LATERAL (SELECT coalesce(sum(c.amount),0) AS total FROM finance.scholarship_fee_credit c WHERE c.tenant_id=d.tenant_id AND c.disbursement_id=d.id) c WHERE d.tenant_id=?::uuid AND (c.total>d.amount OR (c.total>0 AND (d.status<>'SETTLED' OR d.method<>'FEE_CREDIT'))) LIMIT 1"
        };
        String[] names={"payment","demand","scholarship"};
        try(var c=connect();var q=c.createStatement()) {
            q.execute("SET ROLE etutor_financial_guard_owner");
            c.setAutoCommit(false);
            q.execute("SELECT set_config('app.tenant_id','"+target.tenant()+"',true)");
            for(int i=0;i<queries.length;i++) {
                try(var p=c.prepareStatement("EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT) "+queries[i])) {
                    p.setString(1,target.tenant());
                    System.out.printf("PROFILE: accounts=%d check=%s%n",size,names[i]);
                    try(var rs=p.executeQuery()) {
                        while(rs.next()) System.out.println(rs.getString(1));
                    }
                }
            }
            c.rollback();
        }
    }

    // Exact V038 predicates, with JDBC parameters in place of PL/pgSQL variables.
    private void profileTargeted(Target target,int size) throws SQLException {
        String[] queries={
            "SELECT 1 FROM finance.payment p CROSS JOIN LATERAL (SELECT coalesce(sum(a.amount),0) AS total FROM finance.allocation a WHERE a.tenant_id=?::uuid AND a.payment_id=p.id) a CROSS JOIN LATERAL (SELECT coalesce(sum(r.amount),0) AS total FROM finance.refund_request r WHERE r.tenant_id=?::uuid AND r.payment_id=p.id AND r.status IN ('REQUESTED','APPROVED','SETTLED')) r WHERE p.tenant_id=?::uuid AND p.id=ANY(?::uuid[]) AND (a.total+r.total>p.amount OR (p.status<>'SETTLED' AND a.total+r.total>0)) LIMIT 1",
            "SELECT 1 FROM finance.demand d CROSS JOIN LATERAL (SELECT coalesce(sum(a.amount),0) AS total FROM finance.allocation a WHERE a.tenant_id=?::uuid AND a.demand_id=d.id) a CROSS JOIN LATERAL (SELECT coalesce(sum(c.amount),0) AS total FROM finance.scholarship_fee_credit c WHERE c.tenant_id=?::uuid AND c.demand_id=d.id) c WHERE d.tenant_id=?::uuid AND d.id=ANY(?::uuid[]) AND a.total+c.total>d.amount LIMIT 1",
            "SELECT 1 FROM finance.scholarship_disbursement d CROSS JOIN LATERAL (SELECT coalesce(sum(c.amount),0) AS total FROM finance.scholarship_fee_credit c WHERE c.tenant_id=?::uuid AND c.disbursement_id=d.id) c WHERE d.tenant_id=?::uuid AND d.id=ANY(?::uuid[]) AND (c.total>d.amount OR (c.total>0 AND (d.status<>'SETTLED' OR d.method<>'FEE_CREDIT'))) LIMIT 1"
        };
        String[] names={"payment","demand","scholarship"};
        try(var c=connect();var q=c.createStatement()) {
            q.execute("SET ROLE etutor_financial_guard_owner");
            c.setAutoCommit(false);
            q.execute("SELECT set_config('app.tenant_id','"+target.tenant()+"',true)");
            String demand;
            try(var p=c.prepareStatement("SELECT demand_id FROM finance.allocation WHERE tenant_id=?::uuid AND payment_id=?::uuid")) {
                p.setString(1,target.tenant()); p.setString(2,target.payment());
                try(var rs=p.executeQuery()) { assertTrue(rs.next()); demand=rs.getString(1); assertFalse(rs.next()); }
            }
            String scholarship=null;
            try(var p=c.prepareStatement("SELECT disbursement_id FROM finance.scholarship_fee_credit WHERE tenant_id=?::uuid AND demand_id=?::uuid")) {
                p.setString(1,target.tenant()); p.setString(2,demand);
                try(var rs=p.executeQuery()) { if(rs.next()) { scholarship=rs.getString(1); assertFalse(rs.next()); } }
            }
            String[] ids={target.payment(),demand,scholarship==null?UUID.randomUUID().toString():scholarship};
            for(int i=0;i<queries.length;i++) {
                try(var p=c.prepareStatement("EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT) "+queries[i])) {
                    int n=i==2?2:3;
                    for(int k=1;k<=n;k++) p.setString(k,target.tenant());
                    p.setArray(n+1,c.createArrayOf("uuid",new String[]{ids[i]}));
                    System.out.printf("TARGETED_PROFILE: accounts=%d check=%s key_present=%s%n",size,names[i],i!=2||scholarship!=null);
                    try(var rs=p.executeQuery()) { while(rs.next()) System.out.println(rs.getString(1)); }
                }
            }
            c.rollback();
        }
    }

    // Extended-only set-based fixture creation; all database triggers remain active.
    private void bulkFixture(Statement q,String tenant,int from,int to) throws SQLException {
        q.execute("SELECT set_config('app.tenant_id','"+tenant+"',true)");
        q.execute("CREATE TEMP TABLE scale_fixture ON COMMIT DROP AS SELECT '"+tenant+"'::uuid AS tenant_id,i,gen_random_uuid() AS a,gen_random_uuid() AS d,gen_random_uuid() AS p,gen_random_uuid() AS b,gen_random_uuid() AS y,gen_random_uuid() AS pr,gen_random_uuid() AS g,gen_random_uuid() AS st,gen_random_uuid() AS n,gen_random_uuid() AS h,gen_random_uuid() AS fs,gen_random_uuid() AS fi FROM generate_series("+from+","+ (to-1)+") AS i");
        { long start=System.nanoTime(); assertEquals(to-from,q.executeUpdate("INSERT INTO institution.branch(tenant_id,id,code,name,status) SELECT tenant_id,b,('B'||i),'Branch','ACTIVE' FROM scale_fixture")); System.out.printf(Locale.ROOT,"SEED_TABLE: table=institution.branch rows=%d seconds=%.3f%n",to-from,(System.nanoTime()-start)/1e9); }
        { long start=System.nanoTime(); assertEquals(to-from,q.executeUpdate("INSERT INTO academic.academic_year(tenant_id,id,code,starts_on,ends_on,status) SELECT tenant_id,y,('Y'||i),DATE '2027-04-01',DATE '2028-03-31','ACTIVE' FROM scale_fixture")); System.out.printf(Locale.ROOT,"SEED_TABLE: table=academic.academic_year rows=%d seconds=%.3f%n",to-from,(System.nanoTime()-start)/1e9); }
        { long start=System.nanoTime(); assertEquals(to-from,q.executeUpdate("INSERT INTO academic.program(tenant_id,id,code,name,kind) SELECT tenant_id,pr,('P'||i),'School','SCHOOL' FROM scale_fixture")); System.out.printf(Locale.ROOT,"SEED_TABLE: table=academic.program rows=%d seconds=%.3f%n",to-from,(System.nanoTime()-start)/1e9); }
        { long start=System.nanoTime(); assertEquals(to-from,q.executeUpdate("INSERT INTO academic.learning_group(tenant_id,id,branch_id,year_id,program_id,code,capacity) SELECT tenant_id,g,b,y,pr,('G'||i),40 FROM scale_fixture")); System.out.printf(Locale.ROOT,"SEED_TABLE: table=academic.learning_group rows=%d seconds=%.3f%n",to-from,(System.nanoTime()-start)/1e9); }
        { long start=System.nanoTime(); assertEquals(to-from,q.executeUpdate("INSERT INTO student.person(tenant_id,id,student_no,legal_name) SELECT tenant_id,st,('S'||i),'Synthetic' FROM scale_fixture")); System.out.printf(Locale.ROOT,"SEED_TABLE: table=student.person rows=%d seconds=%.3f%n",to-from,(System.nanoTime()-start)/1e9); }
        { long start=System.nanoTime(); assertEquals(to-from,q.executeUpdate("INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,starts_on,status) SELECT tenant_id,n,st,g,DATE '2027-04-01','ACTIVE' FROM scale_fixture")); System.out.printf(Locale.ROOT,"SEED_TABLE: table=student.enrollment rows=%d seconds=%.3f%n",to-from,(System.nanoTime()-start)/1e9); }
        { long start=System.nanoTime(); assertEquals(to-from,q.executeUpdate("INSERT INTO finance.fee_head SELECT tenant_id,h,('H'||i),'Tuition','REVENUE' FROM scale_fixture")); System.out.printf(Locale.ROOT,"SEED_TABLE: table=finance.fee_head rows=%d seconds=%.3f%n",to-from,(System.nanoTime()-start)/1e9); }
        { long start=System.nanoTime(); assertEquals(to-from,q.executeUpdate("INSERT INTO finance.fee_structure SELECT tenant_id,fs,g,1,'INR','PUBLISHED' FROM scale_fixture")); System.out.printf(Locale.ROOT,"SEED_TABLE: table=finance.fee_structure rows=%d seconds=%.3f%n",to-from,(System.nanoTime()-start)/1e9); }
        { long start=System.nanoTime(); assertEquals(to-from,q.executeUpdate("INSERT INTO finance.installment SELECT tenant_id,fi,fs,h,DATE '2027-05-01',2000 FROM scale_fixture")); System.out.printf(Locale.ROOT,"SEED_TABLE: table=finance.installment rows=%d seconds=%.3f%n",to-from,(System.nanoTime()-start)/1e9); }
        { long start=System.nanoTime(); assertEquals(to-from,q.executeUpdate("INSERT INTO finance.fee_account SELECT tenant_id,a,n,'INR' FROM scale_fixture")); System.out.printf(Locale.ROOT,"SEED_TABLE: table=finance.fee_account rows=%d seconds=%.3f%n",to-from,(System.nanoTime()-start)/1e9); }
        { long start=System.nanoTime(); assertEquals(to-from,q.executeUpdate("INSERT INTO finance.demand SELECT tenant_id,d,a,fi,2000,DATE '2027-05-01' FROM scale_fixture")); System.out.printf(Locale.ROOT,"SEED_TABLE: table=finance.demand rows=%d seconds=%.3f%n",to-from,(System.nanoTime()-start)/1e9); }
        { long start=System.nanoTime(); assertEquals(to-from,q.executeUpdate("INSERT INTO finance.payment(tenant_id,id,account_id,currency,amount,idempotency_key,provider,provider_account,status) SELECT tenant_id,p,a,'INR',1000,('P'||i),'TEST','A','SETTLED' FROM scale_fixture")); System.out.printf(Locale.ROOT,"SEED_TABLE: table=finance.payment rows=%d seconds=%.3f%n",to-from,(System.nanoTime()-start)/1e9); }
        { long start=System.nanoTime(); assertEquals(to-from,q.executeUpdate("INSERT INTO finance.allocation SELECT tenant_id,p,d,a,800 FROM scale_fixture")); System.out.printf(Locale.ROOT,"SEED_TABLE: table=finance.allocation rows=%d seconds=%.3f%n",to-from,(System.nanoTime()-start)/1e9); }
    }

    private Target fixture(Statement q, String existing, int i) throws SQLException {
        String t=existing==null?UUID.randomUUID().toString():existing;
        String a=UUID.randomUUID().toString(), d=UUID.randomUUID().toString(), p=UUID.randomUUID().toString();
        String b=UUID.randomUUID().toString(), y=UUID.randomUUID().toString(), pr=UUID.randomUUID().toString(), g=UUID.randomUUID().toString();
        String st=UUID.randomUUID().toString(), n=UUID.randomUUID().toString(), h=UUID.randomUUID().toString(), fs=UUID.randomUUID().toString(), fi=UUID.randomUUID().toString();
        if(existing==null) q.execute("INSERT INTO platform.tenant(id,slug,display_name,status) VALUES('"+t+"','workload-"+t+"','Workload','ACTIVE')");
        q.execute("SELECT set_config('app.tenant_id','"+t+"',false)");
        q.execute("INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES('"+t+"','"+b+"','B"+i+"','Branch','ACTIVE')");
        q.execute("INSERT INTO academic.academic_year(tenant_id,id,code,starts_on,ends_on,status) VALUES('"+t+"','"+y+"','Y"+i+"','2027-04-01','2028-03-31','ACTIVE')");
        q.execute("INSERT INTO academic.program(tenant_id,id,code,name,kind) VALUES('"+t+"','"+pr+"','P"+i+"','School','SCHOOL')");
        q.execute("INSERT INTO academic.learning_group(tenant_id,id,branch_id,year_id,program_id,code,capacity) VALUES('"+t+"','"+g+"','"+b+"','"+y+"','"+pr+"','G"+i+"',40)");
        q.execute("INSERT INTO student.person(tenant_id,id,student_no,legal_name) VALUES('"+t+"','"+st+"','S"+i+"','Synthetic')");
        q.execute("INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,starts_on,status) VALUES('"+t+"','"+n+"','"+st+"','"+g+"','2027-04-01','ACTIVE')");
        q.execute("INSERT INTO finance.fee_head VALUES('"+t+"','"+h+"','H"+i+"','Tuition','REVENUE')");
        q.execute("INSERT INTO finance.fee_structure VALUES('"+t+"','"+fs+"','"+g+"',1,'INR','PUBLISHED')");
        q.execute("INSERT INTO finance.installment VALUES('"+t+"','"+fi+"','"+fs+"','"+h+"','2027-05-01',2000)");
        q.execute("INSERT INTO finance.fee_account VALUES('"+t+"','"+a+"','"+n+"','INR')");
        q.execute("INSERT INTO finance.demand VALUES('"+t+"','"+d+"','"+a+"','"+fi+"',2000,'2027-05-01')");
        q.execute("INSERT INTO finance.payment(tenant_id,id,account_id,currency,amount,idempotency_key,provider,provider_account,status) VALUES('"+t+"','"+p+"','"+a+"','INR',1000,'P"+i+"','TEST','A','SETTLED')");
        q.execute("INSERT INTO finance.allocation VALUES('"+t+"','"+p+"','"+d+"','"+a+"',800)");
        return new Target(t,p);
    }

    @Test void committedUpdates() throws Exception {
        String p;
        try(var c=connect();var q=c.createStatement();var rs=q.executeQuery("SELECT payment_id FROM finance.allocation WHERE tenant_id='"+TENANT+"'")) {
            assertTrue(rs.next()); p=rs.getString(1); assertFalse(rs.next());
        }
        runWorkload("hot_row",Collections.nCopies(8,new Target(TENANT,p)));
    }

    private void runWorkload(String scenario,List<Target> targets) throws Exception {
        runWorkload(scenario,targets,null,20);
    }

    private void runWorkload(String scenario,List<Target> targets,String role,int iterations) throws Exception {
        runWorkload(scenario,targets,role,iterations,"allocation");
    }

    private void runWorkload(String scenario,List<Target> targets,String role,int iterations,String table) throws Exception {
        int amount=table.equals("allocation")?800:table.equals("refund_request")?100:400;
        // Disposable fixtures; run only in the isolated validation database.
        for (int workers : new int[]{1,2,4,8}) {
            var ready = new CountDownLatch(workers);
            var start = new CountDownLatch(1);
            try (var pool = Executors.newVirtualThreadPerTaskExecutor()) {
                List<Future<List<Double>>> futures = new ArrayList<>();
                for (int w=0; w<workers; w++) {
                    Target target=targets.get(w);
                    futures.add(pool.submit(() -> {
                        List<Double> samples = new ArrayList<>();
                        try (var c=connect(); var q=c.createStatement()) {
                            q.execute("SET statement_timeout='15s'");
                            if(role!=null) {
                                q.execute("SET ROLE "+role);
                                try(var rs=q.executeQuery("SELECT current_user, rolsuper, rolbypassrls FROM pg_roles WHERE rolname=current_user")) {
                                    assertTrue(rs.next());
                                    assertEquals(role,rs.getString(1));
                                    assertFalse(rs.getBoolean(2));
                                    assertFalse(rs.getBoolean(3));
                                }
                            }
                            c.setAutoCommit(false);
                            ready.countDown();
                            if (!start.await(30, TimeUnit.SECONDS)) throw new TimeoutException("start");
                            for (int i=0; i<iterations; i++) {
                                long began=System.nanoTime();
                                try {
                                    q.execute("SELECT set_config('app.tenant_id','"+target.tenant()+"',true)");
                                    String predicate="tenant_id='"+target.tenant()+"' AND "+(table.equals("scholarship_fee_credit")?"demand_id=(SELECT demand_id FROM finance.allocation WHERE tenant_id='"+target.tenant()+"' AND payment_id='"+target.payment()+"')":"payment_id='"+target.payment()+"'");
                                    assertEquals(1,q.executeUpdate("UPDATE finance."+table+" SET amount=CASE WHEN amount="+amount+" THEN "+(amount+1)+" ELSE "+amount+" END WHERE "+predicate));
                                    c.commit();
                                    samples.add((System.nanoTime()-began)/1_000_000.0);
                                } catch (Exception | AssertionError e) {
                                    c.rollback();
                                    throw e;
                                }
                            }
                        }
                        return samples;
                    }));
                }
                boolean allReady=ready.await(30,TimeUnit.SECONDS);
                long began=System.nanoTime();
                start.countDown();
                assertTrue(allReady,"workers ready");
                List<Double> samples=new ArrayList<>();
                for (var f:futures) samples.addAll(f.get(300,TimeUnit.SECONDS));
                double seconds=(System.nanoTime()-began)/1_000_000_000.0;
                Collections.sort(samples);
                assertEquals(workers*iterations,samples.size());
                System.out.printf(Locale.ROOT,"WORKLOAD: scenario=%s workers=%d commits=%d p50_ms=%.3f p95_ms=%.3f commits_per_second=%.3f%n",
                    scenario,workers,samples.size(),samples.get((int)Math.ceil(samples.size()*0.50)-1),
                    samples.get((int)Math.ceil(samples.size()*0.95)-1),samples.size()/seconds);
            }
        }
        for(Target target:new HashSet<>(targets)) try (var c=connect();var q=c.createStatement()) {
            q.execute("SELECT set_config('app.tenant_id','"+target.tenant()+"',false)");
            String predicate="tenant_id='"+target.tenant()+"' AND "+(table.equals("scholarship_fee_credit")?"demand_id=(SELECT demand_id FROM finance.allocation WHERE tenant_id='"+target.tenant()+"' AND payment_id='"+target.payment()+"')":"payment_id='"+target.payment()+"'");
            try(var rs=q.executeQuery("SELECT count(*),min(amount),max(amount) FROM finance."+table+" WHERE "+predicate)) {
                assertTrue(rs.next());
                assertEquals(1,rs.getInt(1));
                assertEquals(amount,rs.getInt(2));
                assertEquals(amount,rs.getInt(3));
            }
        }
    }
}
