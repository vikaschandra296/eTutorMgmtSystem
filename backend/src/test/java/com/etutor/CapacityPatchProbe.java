package com.etutor;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.sql.Connection;
import java.sql.DriverManager;
import java.time.Duration;
import java.util.UUID;
import java.util.concurrent.TimeUnit;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.datasource.DriverManagerDataSource;

import static org.junit.jupiter.api.Assertions.*;

final class CapacityPatchProbe {
    private static final String FIRST = """
        {"capacity":14,"expectedCapacity":13,"expectedRevision":1}
        """;
    private static final String REDUCTION = """
        {"capacity":1,"expectedCapacity":2,"expectedRevision":4}
        """;

    static void run(String url, String user, String password, UUID tenant, UUID group,
            String base, String token, String otherTenant) throws Exception {
        var uri = URI.create(base + group + "/capacity");
        var admin = new JdbcTemplate(new DriverManagerDataSource(url, user, password));
        var json = new ObjectMapper();
        try (var client = HttpClient.newHttpClient()) {
            assertEquals(401, client.send(request(uri, null, "first", FIRST), HttpResponse.BodyHandlers.ofString()).statusCode());
            assertEquals(403, send(client, uri, otherTenant, "first", FIRST).statusCode());
            var privateUri = URI.create(base + new UUID(0, 42) + "/capacity");
            assertEquals(404, send(client, privateUri, token, "first", FIRST).statusCode());
            assertEquals(400, send(client, uri, token, null, FIRST).statusCode());
            assertEquals(400, send(client, uri, token, "first", FIRST.replace("14", "14.5")).statusCode());

            var first = send(client, uri, token, "first", FIRST);
            assertEquals(200, first.statusCode(), first.body());
            assertEquals(14, json.readTree(first.body()).required("capacity").intValue());
            assertEquals(2, json.readTree(first.body()).required("revision").longValue());
            assertEquals(409, send(client, uri, token, "first", FIRST.replace("14", "15")).statusCode());
            assertEquals(409, send(client, uri, token, "unused", FIRST).statusCode());
            assertEquals(0, admin.queryForObject("""
                SELECT count(*) FROM integration.idempotency_request
                WHERE tenant_id = ? AND idempotency_key = 'unused'
                """, Integer.class, tenant));
            var second = send(client, uri, token, "second", """
                {"capacity":2,"expectedCapacity":14,"expectedRevision":2}
                """);
            assertEquals(200, second.statusCode(), second.body());
            assertEquals(json.readTree(first.body()), json.readTree(send(client, uri, token, "first", FIRST).body()));

            // The first hold consumes one seat. Keep a second hold uncommitted until
            // PostgreSQL confirms the HTTP capacity update is waiting for it.
            try (var admission = DriverManager.getConnection(url, user, password)) {
                admission.setAutoCommit(false);
                acquireSeat(admission, tenant, group, "FIRST");
                admission.commit();
                int blocker;
                try (var statement = admission.createStatement();
                     var rows = statement.executeQuery("SELECT pg_backend_pid()")) {
                    assertTrue(rows.next());
                    blocker = rows.getInt(1);
                }
                acquireSeat(admission, tenant, group, "SECOND");
                var pending = client.sendAsync(request(uri, token, "race", REDUCTION), HttpResponse.BodyHandlers.ofString());
                awaitBlockedUpdate(admin, blocker);
                admission.commit();
                var rejected = pending.get(20, TimeUnit.SECONDS);
                assertEquals(409, rejected.statusCode(), rejected.body());
                assertEquals(409, json.readTree(rejected.body()).required("status").intValue());
            }

            assertEquals(2, admin.queryForObject("SELECT capacity FROM academic.learning_group WHERE tenant_id=? AND id=?",
                Integer.class, tenant, group));
            assertEquals(2, admin.queryForObject("""
                SELECT count(*) FROM admission.seat_reservation WHERE tenant_id=? AND group_id=? AND status='HELD'
                """, Integer.class, tenant, group));
            assertEquals(0, admin.queryForObject("""
                SELECT count(*) FROM integration.idempotency_request WHERE tenant_id=? AND idempotency_key='race'
                """, Integer.class, tenant));
            var occupied = send(client, uri, token, "occupied", REDUCTION.replace("Revision\":4", "Revision\":5"));
            assertEquals(409, occupied.statusCode(), occupied.body());
            assertEquals("Capacity cannot be lower than current occupancy.",
                json.readTree(occupied.body()).required("detail").asText());

            admin.update("DELETE FROM iam.branch_grant WHERE tenant_id=? AND branch_id=?", tenant, group);
            assertEquals(404, send(client, uri, token, "first", FIRST).statusCode(),
                "Replays must recheck branch authorization");
        }
    }

    private static void acquireSeat(Connection connection, UUID tenant, UUID group, String number) throws Exception {
        UUID application = UUID.randomUUID();
        try (var bind = connection.prepareStatement("SELECT set_config('app.tenant_id', ?, true)");
             var applicant = connection.prepareStatement("""
                 INSERT INTO admission.application(tenant_id,id,branch_id,group_id,application_no,applicant_name,status)
                 VALUES (?,?,?,?,?,'Capacity race','APPROVED')
                 """);
             var seat = connection.prepareStatement("""
                 INSERT INTO admission.seat_reservation(tenant_id,application_id,group_id,status,expires_at)
                 VALUES (?,?,?,'HELD',clock_timestamp()+interval '1 hour')
                 """)) {
            bind.setString(1, tenant.toString());
            bind.execute();
            applicant.setObject(1, tenant);
            applicant.setObject(2, application);
            applicant.setObject(3, group);
            applicant.setObject(4, group);
            applicant.setString(5, number);
            applicant.executeUpdate();
            seat.setObject(1, tenant);
            seat.setObject(2, application);
            seat.setObject(3, group);
            seat.executeUpdate();
        }
    }

    private static void awaitBlockedUpdate(JdbcTemplate admin, int blocker) throws InterruptedException {
        long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(10);
        while (System.nanoTime() < deadline) {
            if (Boolean.TRUE.equals(admin.queryForObject("""
                SELECT EXISTS (
                    SELECT 1 FROM pg_stat_activity
                    WHERE query LIKE 'UPDATE academic.learning_group%'
                      AND ? = ANY(pg_blocking_pids(pid))
                )
                """, Boolean.class, blocker))) {
                return;
            }
            Thread.sleep(50);
        }
        fail("Capacity PATCH did not wait for the admission transaction");
    }

    private static HttpResponse<String> send(HttpClient client, URI uri, String token, String key, String body)
            throws Exception {
        return client.send(request(uri, token, key, body), HttpResponse.BodyHandlers.ofString());
    }

    private static HttpRequest request(URI uri, String token, String key, String body) {
        var builder = HttpRequest.newBuilder(uri).timeout(Duration.ofSeconds(25))
            .header("Content-Type", "application/json").method("PATCH", HttpRequest.BodyPublishers.ofString(body));
        if (token != null) {
            builder.header("Authorization", "Bearer " + token);
        }
        if (key != null) {
            builder.header("Idempotency-Key", key);
        }
        return builder.build();
    }
}
