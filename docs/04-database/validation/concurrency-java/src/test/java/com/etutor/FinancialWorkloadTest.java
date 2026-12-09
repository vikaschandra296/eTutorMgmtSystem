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

    @Test void committedUpdates() throws Exception {
        // Disposable legacy fixture; run only in the isolated validation database.
        for (int workers : new int[]{1,2,4,8}) {
            var ready = new CountDownLatch(workers);
            var start = new CountDownLatch(1);
            try (var pool = Executors.newVirtualThreadPerTaskExecutor()) {
                List<Future<List<Double>>> futures = new ArrayList<>();
                for (int w=0; w<workers; w++) {
                    futures.add(pool.submit(() -> {
                        List<Double> samples = new ArrayList<>();
                        try (var c=connect(); var q=c.createStatement()) {
                            q.execute("SET statement_timeout='15s'");
                            c.setAutoCommit(false);
                            ready.countDown();
                            if (!start.await(30, TimeUnit.SECONDS)) throw new TimeoutException("start");
                            for (int i=0; i<20; i++) {
                                long began=System.nanoTime();
                                try {
                                    q.execute("SELECT set_config('app.tenant_id','"+TENANT+"',true)");
                                    assertEquals(1,q.executeUpdate("UPDATE finance.allocation SET amount=CASE WHEN amount=800 THEN 801 ELSE 800 END WHERE tenant_id='"+TENANT+"'"));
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
                for (var f:futures) samples.addAll(f.get(120,TimeUnit.SECONDS));
                double seconds=(System.nanoTime()-began)/1_000_000_000.0;
                Collections.sort(samples);
                assertEquals(workers*20,samples.size());
                System.out.printf(Locale.ROOT,"WORKLOAD: workers=%d commits=%d p50_ms=%.3f p95_ms=%.3f commits_per_second=%.3f%n",
                    workers,samples.size(),samples.get((int)Math.ceil(samples.size()*0.50)-1),
                    samples.get((int)Math.ceil(samples.size()*0.95)-1),samples.size()/seconds);
            }
        }
        try (var c=connect();var q=c.createStatement()) {
            q.execute("SELECT set_config('app.tenant_id','"+TENANT+"',false)");
            try(var rs=q.executeQuery("SELECT count(*),min(amount),max(amount) FROM finance.allocation WHERE tenant_id='"+TENANT+"'")) {
                assertTrue(rs.next());
                assertEquals(1,rs.getInt(1));
                assertEquals(800,rs.getInt(2));
                assertEquals(800,rs.getInt(3));
            }
        }
    }
}
