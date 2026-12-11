package com.etutor;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.TimeUnit;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.datasource.DataSourceTransactionManager;
import org.springframework.jdbc.datasource.DriverManagerDataSource;
import org.springframework.transaction.support.TransactionTemplate;

import static com.etutor.OnboardingProbe.assertStatus;
import static com.etutor.OnboardingProbe.create;
import static org.junit.jupiter.api.Assertions.*;

final class AdmissionEnrollmentProbe {
    private static final String APPLICATIONS = "v1/admissions/applications";
    private static final ObjectMapper JSON = new ObjectMapper();

    static void verify(JdbcTemplate admin, DriverManagerDataSource source, String role, HttpClient client, String base,
            String firstAdmin, String otherTenant, UUID tenant, UUID branch, UUID group, UUID first, String checker) throws Exception {
        var approved = Map.of("branchId", branch, "expectedVersion", 3);
        String firstHold = path(first, "seat-reservation");
        assertStatus(403, client, base, firstHold, firstAdmin, "no-permission", approved);
        admin.update("""
            INSERT INTO iam.role_permission (tenant_id,role_id,permission_code)
            SELECT r.tenant_id,r.id,p.permission FROM iam.role r CROSS JOIN (VALUES
                ('admission.application.reserve'),('admission.application.enroll')
            ) AS p(permission) WHERE r.tenant_id=? AND r.code='INSTITUTION_ADMIN'
            """, tenant);
        assertStatus(404, client, base, firstHold, otherTenant, "other-tenant", approved);
        UUID wrongBranch = admin.queryForObject("""
            SELECT id FROM institution.branch WHERE tenant_id=? AND code='SECOND'
            """, UUID.class, tenant);
        assertStatus(404, client, base, firstHold, firstAdmin, "other-branch",
            Map.of("branchId", wrongBranch, "expectedVersion", 3));
        var enrollment = Map.of("branchId", branch, "expectedVersion", 3,
            "studentNo", "FIRST-STUDENT", "startsOn", "2029-01-05");
        assertStatus(409, client, base, path(first, "enrollment"), firstAdmin, "no-seat", enrollment);

        var capacity = Map.of("capacity", 1, "expectedCapacity", 11, "expectedRevision", 1);
        assertStatus(200, client, base, "PATCH", "v1/academic/learning-groups/" + group + "/capacity",
            firstAdmin, "reduce-to-one", capacity);
        var draft = create(201, client, base, APPLICATIONS, firstAdmin, "race-create",
            Map.of("branchId", branch, "groupId", group, "applicationNo", "RACE-SECOND", "applicantName", "Second applicant"));
        UUID second = UUID.fromString(draft.required("id").asText());
        assertStatus(409, client, base, path(second, "seat-reservation"), firstAdmin, "draft-hold",
            Map.of("branchId", branch, "expectedVersion", 0));
        assertStatus(200, client, base, path(second, "submission"), firstAdmin, "race-submit",
            Map.of("branchId", branch, "expectedVersion", 0));
        assertStatus(200, client, base, path(second, "review"), firstAdmin, "race-review",
            Map.of("branchId", branch, "expectedVersion", 1));
        assertStatus(200, client, base, path(second, "approval"), firstAdmin, "race-approve",
            Map.of("branchId", branch, "expectedVersion", 2));

        HttpResponse<String> firstResult;
        HttpResponse<String> secondResult;
        try (var blocker = source.getConnection()) {
            blocker.setAutoCommit(false);
            try (var lock = blocker.prepareStatement("SELECT id FROM academic.learning_group WHERE tenant_id=? AND id=? FOR NO KEY UPDATE")) {
                lock.setObject(1, tenant);
                lock.setObject(2, group);
                lock.executeQuery().close();
            }
            var pendingFirst = client.sendAsync(reserveRequest(base, first, firstAdmin, approved), HttpResponse.BodyHandlers.ofString());
            var pendingSecond = client.sendAsync(reserveRequest(base, second, firstAdmin, approved), HttpResponse.BodyHandlers.ofString());
            awaitBothBlocked(admin, role);
            blocker.commit();
            firstResult = pendingFirst.get(25, TimeUnit.SECONDS);
            secondResult = pendingSecond.get(25, TimeUnit.SECONDS);
        }
        assertEquals(List.of(200, 409), List.of(firstResult.statusCode(), secondResult.statusCode()).stream().sorted().toList(),
            () -> firstResult.body() + " / " + secondResult.body());
        UUID winner = firstResult.statusCode() == 200 ? first : second;
        UUID loser = winner.equals(first) ? second : first;
        var originalHold = JSON.readTree((winner.equals(first) ? firstResult : secondResult).body());
        assertEquals(1, admin.queryForObject("""
            SELECT count(*) FROM admission.seat_reservation WHERE tenant_id=? AND group_id=? AND status='HELD'
            """, Integer.class, tenant, group));
        assertEquals(originalHold, assertStatus(200, client, base, path(winner, "seat-reservation"), firstAdmin,
            "race-" + winner, approved));

        String conversion = path(winner, "enrollment");
        assertStatus(404, client, base, conversion, otherTenant, "other-tenant", enrollment);
        assertStatus(404, client, base, conversion, firstAdmin, "other-branch",
            Map.of("branchId", wrongBranch, "expectedVersion", 3, "studentNo", "FIRST-STUDENT", "startsOn", "2029-01-05"));
        new TransactionTemplate(new DataSourceTransactionManager(source)).executeWithoutResult(status -> {
            admin.queryForObject("SELECT set_config('app.tenant_id', ?, true)", String.class, tenant.toString());
            admin.update("""
                UPDATE admission.seat_reservation SET expires_at=clock_timestamp()-interval '1 minute'
                WHERE tenant_id=? AND application_id=?
                """, tenant, winner);
        });
        assertStatus(409, client, base, conversion, firstAdmin, "enroll", enrollment);
        var renewed = create(200, client, base, path(winner, "seat-reservation"), firstAdmin, "renewal", approved);
        assertTrue(OffsetDateTime.parse(renewed.required("expiresAt").asText())
            .isAfter(OffsetDateTime.parse(originalHold.required("expiresAt").asText())));

        var enrolled = create(202, client, base, conversion, firstAdmin, "enroll", enrollment);
        UUID enrollmentId = UUID.fromString(enrolled.required("enrollmentId").asText());
        assertEquals("ENROLLING", enrolled.required("status").asText());
        assertEquals(4, enrolled.required("version").longValue());
        assertStatus(409, client, base, conversion, firstAdmin, "duplicate-enrollment", enrollment);
        assertStatus(409, client, base, path(loser, "seat-reservation"), firstAdmin, "after-enrollment", approved);
        assertEquals("COMMITTED", admin.queryForObject("""
            SELECT status FROM admission.seat_reservation WHERE tenant_id=? AND application_id=?
            """, String.class, tenant, winner));
        assertEquals(1, admin.queryForObject("""
            SELECT count(*) FROM student.enrollment WHERE tenant_id=? AND id=? AND application_id=? AND status='ACTIVE'
            """, Integer.class, tenant, enrollmentId, winner));
        assertEquals(1, admin.queryForObject("""
            SELECT count(*) FROM integration.outbox WHERE tenant_id=? AND aggregate_id=?
              AND event_type='EnrollmentFeeInitializationRequested' AND aggregate_version=4
              AND payload->>'enrollmentId'=?
            """, Integer.class, tenant, winner, enrollmentId.toString()));
        verifyFeeInitialization(admin, client, base, firstAdmin, otherTenant, tenant, branch, group, winner, enrollmentId, checker);
    }

    private static void verifyFeeInitialization(JdbcTemplate admin, HttpClient client, String base,
            String firstAdmin, String otherTenant, UUID tenant, UUID branch, UUID group,
            UUID application, UUID enrollment, String checker) throws Exception {
        UUID published = UUID.randomUUID(), unpublished = UUID.randomUUID(), head = UUID.randomUUID();
        admin.update("INSERT INTO finance.fee_head VALUES (?,?,'TUITION','Tuition','REVENUE')", tenant, head);
        admin.update("INSERT INTO finance.fee_structure VALUES (?,?,?,1,'INR','PUBLISHED')", tenant, published, group);
        admin.update("INSERT INTO finance.fee_structure VALUES (?,?,?,2,'INR','DRAFT')", tenant, unpublished, group);
        String action = path(application, "fee-initialization");
        var request = Map.of("branchId", branch, "expectedVersion", 4, "feeStructureId", published);
        assertStatus(403, client, base, action, firstAdmin, "fees", request);
        admin.update("""
            INSERT INTO iam.role_permission (tenant_id,role_id,permission_code)
            SELECT tenant_id,id,'finance.enrollment.initialize'
            FROM iam.role WHERE tenant_id=? AND code='INSTITUTION_ADMIN'
            """, tenant);
        assertStatus(404, client, base, action, otherTenant, "fees", request);
        UUID wrongBranch = admin.queryForObject(
            "SELECT id FROM institution.branch WHERE tenant_id=? AND code='SECOND'", UUID.class, tenant);
        assertStatus(404, client, base, action, firstAdmin, "wrong-branch",
            Map.of("branchId", wrongBranch, "expectedVersion", 4, "feeStructureId", published));
        assertStatus(404, client, base, action, firstAdmin, "fees",
            Map.of("branchId", branch, "expectedVersion", 4, "feeStructureId", unpublished));
        assertStatus(409, client, base, action, firstAdmin, "fees", request);
        assertEquals(0, admin.queryForObject("SELECT count(*) FROM finance.fee_account WHERE tenant_id=? AND enrollment_id=?",
            Integer.class, tenant, enrollment));
        assertEquals("ENROLLING", admin.queryForObject("SELECT status FROM admission.application WHERE tenant_id=? AND id=?",
            String.class, tenant, application));

        admin.update("INSERT INTO finance.installment VALUES (?,?,?,?,DATE '2029-02-01',125.2500)",
            tenant, UUID.randomUUID(), published, head);
        admin.update("INSERT INTO finance.installment VALUES (?,?,?,?,DATE '2029-03-01',225.7500)",
            tenant, UUID.randomUUID(), published, head);
        var initialized = create(200, client, base, action, firstAdmin, "fees", request);
        assertEquals("ENROLLED", initialized.required("status").asText());
        assertEquals(5, initialized.required("version").longValue());
        assertEquals(2, initialized.required("demandCount").intValue());
        UUID feeAccount = UUID.fromString(initialized.required("feeAccountId").asText());
        assertEquals("INR", admin.queryForObject("""
            SELECT currency FROM finance.fee_account WHERE tenant_id=? AND id=? AND enrollment_id=?
            """, String.class, tenant, feeAccount, enrollment));
        assertEquals(List.of("125.2500@2029-02-01", "225.7500@2029-03-01"), admin.queryForList("""
            SELECT amount::text||'@'||due_on::text FROM finance.demand WHERE tenant_id=? AND account_id=? ORDER BY due_on
            """, String.class, tenant, feeAccount));
        assertStatus(409, client, base, action, firstAdmin, "duplicate-fees", request);
        assertEquals(1, admin.queryForObject("""
            SELECT count(*) FROM integration.outbox WHERE tenant_id=? AND aggregate_id=?
              AND event_type='StudentEnrolled' AND aggregate_version=5
              AND payload->>'feeAccountId'=?
            """, Integer.class, tenant, application, feeAccount.toString()));
        verifyOfflineCollection(admin, client, base, firstAdmin, otherTenant, tenant, branch, wrongBranch, feeAccount, checker);
    }

    private static void verifyOfflineCollection(JdbcTemplate admin, HttpClient client, String base, String firstAdmin,
            String otherTenant, UUID tenant, UUID branch, UUID wrongBranch, UUID account, String checker) throws Exception {
        String action = "v1/finance/offline-collections";
        var payment = Map.of("branchId", branch, "feeAccountId", account, "cashReference", "CASH-001", "amount", "125.25");
        assertStatus(401, client, base, action, null, "cash", payment);
        assertStatus(403, client, base, action, firstAdmin, "cash", payment);
        admin.update("""
            INSERT INTO iam.role_permission (tenant_id,role_id,permission_code)
            SELECT tenant_id,id,'finance.offline_collection.record'
            FROM iam.role WHERE tenant_id=? AND code='INSTITUTION_ADMIN'
            """, tenant);
        assertStatus(404, client, base, action, otherTenant, "cash", payment);
        assertStatus(404, client, base, action, firstAdmin, "cash",
            Map.of("branchId", wrongBranch, "feeAccountId", account, "cashReference", "CASH-001", "amount", "125.25"));
        assertStatus(400, client, base, action, firstAdmin, "cash",
            Map.of("branchId", branch, "feeAccountId", account, "cashReference", "CASH-001", "amount", "125.25001"));

        var pending = create(202, client, base, action, firstAdmin, "cash", payment);
        UUID paymentId = UUID.fromString(pending.required("paymentId").asText());
        assertEquals(account.toString(), pending.required("feeAccountId").asText());
        assertEquals("PENDING", pending.required("status").asText());
        assertEquals("INR", pending.required("currency").asText());
        assertEquals("125.2500", pending.required("amount").asText());
        assertEquals(pending, assertStatus(202, client, base, action, firstAdmin, "cash",
            Map.of("branchId", branch, "feeAccountId", account, "cashReference", "CASH-001", "amount", "125.2500")));
        assertStatus(409, client, base, action, firstAdmin, "cash",
            Map.of("branchId", branch, "feeAccountId", account, "cashReference", "CASH-001", "amount", "126"));
        assertStatus(409, client, base, action, firstAdmin, "new-key", payment);
        assertEquals(1, admin.queryForObject("""
            SELECT count(*) FROM finance.payment p JOIN finance.offline_collection c
              ON c.tenant_id=p.tenant_id AND c.payment_id=p.id
            JOIN iam.membership m ON m.tenant_id=c.tenant_id AND m.id=c.recorded_by
            WHERE p.tenant_id=? AND p.id=? AND p.account_id=? AND p.status='PENDING'
              AND p.amount=125.2500 AND p.currency='INR' AND c.branch_id=? AND m.subject='invited-administrator'
            """, Integer.class, tenant, paymentId, account, branch));
        assertEquals(0, admin.queryForObject("""
            SELECT count(*) FROM finance.receipt WHERE tenant_id=? AND payment_id=?
            """, Integer.class, tenant, paymentId));
        assertEquals(0, admin.queryForObject("""
            SELECT count(*) FROM finance.allocation WHERE tenant_id=? AND payment_id=?
            """, Integer.class, tenant, paymentId));
        verifyOfflineApproval(admin, client, base, firstAdmin, otherTenant, checker, tenant, branch, wrongBranch, paymentId);
    }

    private static void verifyOfflineApproval(JdbcTemplate admin, HttpClient client, String base, String maker,
            String otherTenant, String checkerToken, UUID tenant, UUID branch, UUID wrongBranch, UUID payment)
            throws Exception {
        UUID checker = UUID.randomUUID(), checkerRole = UUID.randomUUID();
        admin.update("INSERT INTO iam.membership (tenant_id,id,issuer,subject,status) VALUES (?,?,?,'cash-checker','ACTIVE')",
            tenant, checker, "https://issuer.example.invalid");
        admin.update("INSERT INTO iam.role VALUES (?,?,'CASH_CHECKER')", tenant, checkerRole);
        admin.update("INSERT INTO iam.membership_role VALUES (?,?,?)", tenant, checker, checkerRole);
        admin.update("INSERT INTO iam.branch_grant VALUES (?,?,?),(?,?,?)", tenant, checker, branch, tenant, checker, wrongBranch);
        String action = "v1/finance/offline-collections/" + payment + "/approval";
        var request = Map.of("branchId", branch, "effectiveOn", "2029-02-01");
        assertStatus(403, client, base, action, checkerToken, "cash-approval", request);
        admin.update("INSERT INTO iam.role_permission VALUES (?,?,'finance.offline_collection.approve')", tenant, checkerRole);
        admin.update("""
            INSERT INTO iam.role_permission (tenant_id,role_id,permission_code)
            SELECT tenant_id,id,'finance.offline_collection.approve' FROM iam.role
            WHERE tenant_id=? AND code='INSTITUTION_ADMIN'
            """, tenant);
        assertStatus(403, client, base, action, maker, "cash-approval", request);
        assertStatus(404, client, base, action, otherTenant, "cash-approval", request);
        assertStatus(404, client, base, action, checkerToken, "cash-approval",
            Map.of("branchId", wrongBranch, "effectiveOn", "2029-02-01"));
        assertStatus(409, client, base, action, checkerToken, "cash-approval", request);
        assertEquals("PENDING", admin.queryForObject("SELECT status FROM finance.payment WHERE tenant_id=? AND id=?",
            String.class, tenant, payment));

        UUID cash = UUID.randomUUID(), liabilities = UUID.randomUUID();
        admin.update("""
            INSERT INTO finance.ledger_account VALUES (?,?,'CASH','Cash','ASSET','INR'),
                (?,?,'UNAPPLIED','Unapplied collections','LIABILITY','INR')
            """, tenant, cash, tenant, liabilities);
        admin.update("INSERT INTO finance.offline_cash_posting_config VALUES (?,?,'INR',?,?)",
            tenant, branch, cash, liabilities);

        // A late failure must roll back settlement, both journal lines, the receipt counter and the retry record.
        admin.execute("REVOKE INSERT (tenant_id,id,payment_id,receipt_no) ON finance.receipt FROM etutor_offline_cash_poster");
        try {
            assertStatus(403, client, base, action, checkerToken, "cash-approval", request);
            assertEquals("PENDING", admin.queryForObject("SELECT status FROM finance.payment WHERE tenant_id=? AND id=?",
                String.class, tenant, payment));
            assertEquals(0, admin.queryForObject("SELECT count(*) FROM finance.journal WHERE tenant_id=? AND reference=?",
                Integer.class, tenant, "offline-cash:" + payment));
            assertEquals(0, admin.queryForObject(
                "SELECT count(*) FROM finance.offline_cash_receipt_counter WHERE tenant_id=?", Integer.class, tenant));
        } finally {
            admin.execute("GRANT INSERT (tenant_id,id,payment_id,receipt_no) ON finance.receipt TO etutor_offline_cash_poster");
        }
        var settled = create(200, client, base, action, checkerToken, "cash-approval", request);
        UUID journal = UUID.fromString(settled.required("journalId").asText());
        UUID receipt = UUID.fromString(settled.required("receiptId").asText());
        assertEquals("SETTLED", settled.required("status").asText());
        assertEquals("OFFLINE-CASH-1", settled.required("receiptNumber").asText());
        assertEquals("125.2500", settled.required("amount").asText());
        assertStatus(409, client, base, action, checkerToken, "another-key", request);
        assertEquals(List.of(cash + "=125.2500/0.0000", liabilities + "=0.0000/125.2500"), admin.queryForList("""
            SELECT account_id::text||'='||debit::text||'/'||credit::text FROM finance.journal_line
            WHERE tenant_id=? AND journal_id=? ORDER BY line_no
            """, String.class, tenant, journal));
        assertEquals(1, admin.queryForObject("""
            SELECT count(*) FROM finance.offline_collection c
            JOIN finance.payment p ON p.tenant_id=c.tenant_id AND p.id=c.payment_id
            JOIN finance.journal j ON j.tenant_id=c.tenant_id AND j.id=c.journal_id
            JOIN finance.receipt r ON r.tenant_id=p.tenant_id AND r.payment_id=p.id
            WHERE c.tenant_id=? AND p.id=? AND c.approved_by=? AND c.approved_by<>c.recorded_by
              AND p.status='SETTLED' AND j.status='POSTED' AND j.posted_by=c.approved_by AND j.created_by=c.recorded_by
              AND j.effective_on=DATE '2029-02-01' AND r.id=?
            """, Integer.class, tenant, payment, checker, receipt));
        assertEquals(1, admin.queryForObject("""
            SELECT count(*) FROM integration.outbox WHERE tenant_id=? AND aggregate_id=? AND event_type='PaymentPosted'
            """, Integer.class, tenant, payment));
        assertEquals(0, admin.queryForObject("SELECT count(*) FROM finance.allocation WHERE tenant_id=? AND payment_id=?",
            Integer.class, tenant, payment));
    }

    private static String path(UUID application, String action) {
        return APPLICATIONS + "/" + application + "/" + action;
    }

    private static HttpRequest reserveRequest(String base, UUID application, String bearer, Map<String, ?> body)
            throws Exception {
        return HttpRequest.newBuilder(URI.create(base + path(application, "seat-reservation"))).timeout(Duration.ofSeconds(40))
            .header("Authorization", "Bearer " + bearer).header("Content-Type", "application/json")
            .header("Idempotency-Key", "race-" + application).POST(HttpRequest.BodyPublishers.ofString(JSON.writeValueAsString(body)))
            .build();
    }

    private static void awaitBothBlocked(JdbcTemplate admin, String role) throws InterruptedException {
        long until = System.nanoTime() + TimeUnit.SECONDS.toNanos(15);
        while (System.nanoTime() < until) {
            int blocked = admin.queryForObject("""
                SELECT count(*) FROM pg_stat_activity
                WHERE usename=? AND wait_event_type='Lock' AND query LIKE '%admission.reserve_application_seat%'
                """, Integer.class, role);
            if (blocked == 2) {
                return;
            }
            Thread.sleep(30);
        }
        fail("Both HTTP seat reservation transactions must overlap while waiting on the same group");
    }
}
