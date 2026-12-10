package com.etutor;

import com.zaxxer.hikari.HikariConfig;
import com.zaxxer.hikari.HikariDataSource;
import java.sql.Connection;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class PoolIsolationTest {
    @Test void contextDoesNotLeakAcrossTransactions() throws Exception {
        var config = new HikariConfig();
        config.setJdbcUrl(System.getenv("POOL_JDBC_URL"));
        config.setUsername("etutor_context_probe");
        config.setPassword(System.getenv("POOL_TEST_PASSWORD"));
        config.setMaximumPoolSize(1);
        config.setAutoCommit(false);
        try (var pool = new HikariDataSource(config)) {
            long pid;
            try (var c = pool.getConnection()) {
                pid = scalar(c, "select pg_backend_pid()");
                assertEquals(0, scalar(c, "select count(*) from iam.membership"));
                bind(c, "a4100000-0000-4000-8000-000000000001");
                assertEquals(1, scalar(c, "select count(*) from iam.membership"));
                assertEquals(1, scalar(c, "select count(*) from iam.membership where subject='a'"));
                c.commit();
            }
            try (var c = pool.getConnection()) {
                assertEquals(pid, scalar(c, "select pg_backend_pid()"));
                assertEquals(0, scalar(c, "select count(*) from iam.membership"));
                bind(c, "a4100000-0000-4000-8000-000000000002");
                assertEquals(1, scalar(c, "select count(*) from iam.membership"));
                assertEquals(1, scalar(c, "select count(*) from iam.membership where subject='b'"));
                c.rollback();
            }
            try (var c = pool.getConnection()) {
                assertEquals(pid, scalar(c, "select pg_backend_pid()"));
                assertEquals(0, scalar(c, "select count(*) from iam.membership"));
                c.commit();
            }
        }
    }
    private static void bind(Connection c, String tenant) throws Exception {
        try (var s = c.prepareStatement("select set_config('app.tenant_id', ?, true)")) {
            s.setString(1, tenant);
            s.execute();
        }
    }
    private static long scalar(Connection c, String sql) throws Exception {
        try (var s = c.createStatement(); var r = s.executeQuery(sql)) {
            assertTrue(r.next());
            return r.getLong(1);
        }
    }
}
