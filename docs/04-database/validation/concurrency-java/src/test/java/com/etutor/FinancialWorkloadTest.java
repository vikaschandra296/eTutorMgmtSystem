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
                populate(same,separate,100,1000);
                profile(same.getFirst(),1000);
                profileTargeted(same.getFirst(),1000);
                runWorkload("medium_same_tenant",same,role,100);
                runWorkload("medium_different_tenants",separate,role,100);
            } finally {
                q.execute("DROP OWNED BY "+role);
                q.execute("DROP ROLE "+role);
            }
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
                        for(int i=existing;i<size;i++) fixture(stmt,tenant,1000+i);
                        stmt.execute("SELECT set_config('app.tenant_id','"+tenant+"',false)");
                        try(var rs=stmt.executeQuery("SELECT count(*) FROM finance.allocation WHERE tenant_id='"+tenant+"'")) {
                            assertTrue(rs.next()); assertEquals(size,rs.getInt(1));
                        }
                    }
                    stmt.execute("ANALYZE finance.payment");
                    stmt.execute("ANALYZE finance.demand");
                    stmt.execute("ANALYZE finance.allocation");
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
            // Scholarship fixture is empty: explicitly profile an absent key, not a populated credit.
            String[] ids={target.payment(),demand,UUID.randomUUID().toString()};
            for(int i=0;i<queries.length;i++) {
                try(var p=c.prepareStatement("EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT) "+queries[i])) {
                    int n=i==2?2:3;
                    for(int k=1;k<=n;k++) p.setString(k,target.tenant());
                    p.setArray(n+1,c.createArrayOf("uuid",new String[]{ids[i]}));
                    System.out.printf("TARGETED_PROFILE: accounts=%d check=%s key_present=%s%n",size,names[i],i!=2);
                    try(var rs=p.executeQuery()) { while(rs.next()) System.out.println(rs.getString(1)); }
                }
            }
            c.rollback();
        }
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
                                    assertEquals(1,q.executeUpdate("UPDATE finance.allocation SET amount=CASE WHEN amount=800 THEN 801 ELSE 800 END WHERE tenant_id='"+target.tenant()+"' AND payment_id='"+target.payment()+"'"));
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
            try(var rs=q.executeQuery("SELECT count(*),min(amount),max(amount) FROM finance.allocation WHERE tenant_id='"+target.tenant()+"' AND payment_id='"+target.payment()+"'")) {
                assertTrue(rs.next());
                assertEquals(1,rs.getInt(1));
                assertEquals(800,rs.getInt(2));
                assertEquals(800,rs.getInt(3));
            }
        }
    }
}
