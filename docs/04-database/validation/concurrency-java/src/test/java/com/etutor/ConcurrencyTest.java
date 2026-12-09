package com.etutor;

import org.junit.jupiter.api.Test;
import java.sql.*;
import java.util.UUID;
import java.util.concurrent.*;
import static org.junit.jupiter.api.Assertions.*;

class ConcurrencyTest {
    Connection connect() throws SQLException {
        return DriverManager.getConnection("jdbc:postgresql://" + System.getenv("PGHOST") + ":" +
            System.getenv("PGPORT") + "/" + System.getenv("PGDATABASE"),
            System.getenv("PGUSER"), System.getenv("PGPASSWORD"));
    }
    @Test void duplicateBranch() throws Exception {
        UUID tenant = UUID.randomUUID();
        String insert = "INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES('" +
            tenant + "',gen_random_uuid(),'RACE','Race','ACTIVE')";
        try (var observer = connect(); var first = connect(); var second = connect();
             var executor = Executors.newVirtualThreadPerTaskExecutor()) {
            observer.createStatement().execute("INSERT INTO platform.tenant(id,slug,display_name,status) VALUES('" +
                tenant + "','race-" + tenant + "','Race fixture','ACTIVE')");
            first.setAutoCommit(false);
            first.createStatement().executeUpdate(insert);
            String tag = "race-" + tenant;
            second.createStatement().execute("SET application_name='" + tag + "'");
            second.createStatement().execute("SET statement_timeout='15s'");
            Future<String> result = executor.submit(() -> {
                try { second.createStatement().executeUpdate(insert); return "00000"; }
                catch (SQLException e) { return e.getSQLState(); }
            });
            try {
                boolean blocked = false;
                long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(8);
                while (System.nanoTime() < deadline && !result.isDone()) {
                    try (var rows = observer.createStatement().executeQuery("SELECT count(*) FROM pg_stat_activity WHERE application_name='" + tag + "' AND wait_event_type='Lock'")) {
                        rows.next();
                        if (rows.getInt(1) == 1) { blocked = true; break; }
                    }
                    Thread.sleep(100);
                }
                assertTrue(blocked, "Competitor must wait on a database lock");
                first.commit();
                assertEquals("23505", result.get(20, TimeUnit.SECONDS));
                System.out.println("PASS: DB-T744");
                try (var rows = observer.createStatement().executeQuery("SELECT count(*) FROM institution.branch WHERE tenant_id='" + tenant + "' AND code='RACE'")) {
                    rows.next();
                    assertEquals(1, rows.getInt(1));
                }
                System.out.println("PASS: DB-T745");
            } finally {
                first.rollback();
            }
        }
    }
}
