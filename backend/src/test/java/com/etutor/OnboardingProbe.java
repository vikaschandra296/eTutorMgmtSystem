package com.etutor;

import com.fasterxml.jackson.databind.JsonNode;
import com.nimbusds.jose.crypto.RSASSASigner;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.sql.DriverManager;
import java.util.Map;
import java.util.UUID;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.datasource.DriverManagerDataSource;

import static org.junit.jupiter.api.Assertions.*;

final class OnboardingProbe {
    private static final ObjectMapper JSON = new ObjectMapper();
    private static final String ISSUER = "https://issuer.example.invalid";
    private static final String SUBJECT = "capacity-probe";

    static void run(String url, String user, String password, String role, UUID tenant, UUID branch,
            String patchBase, String jwt, String otherTenant, String invitee, String wrongEmail,
            String inviteeOtherTenant, RSASSASigner signer) throws Exception {
        var source = new DriverManagerDataSource(url, user, password);
        var admin = new JdbcTemplate(source);
        admin.execute("""
            GRANT EXECUTE ON FUNCTION finance.request_offline_cash_allocation(uuid,uuid,uuid,uuid,numeric,date),
                finance.approve_offline_cash_allocation(uuid,uuid,uuid) TO
            """ + role);
        admin.execute("""
            GRANT EXECUTE ON FUNCTION finance.pending_offline_cash_allocations(text,text,uuid,timestamptz,uuid,integer) TO
            """ + role);
        admin.execute("GRANT EXECUTE ON FUNCTION finance.approve_offline_cash(uuid,uuid,uuid,date) TO " + role);
        admin.execute("GRANT EXECUTE ON FUNCTION finance.record_offline_cash(uuid,uuid,uuid,text,numeric) TO " + role);
        admin.execute("GRANT EXECUTE ON FUNCTION finance.initialize_enrollment_fees(uuid,uuid,uuid,bigint,uuid) TO " + role);
        admin.execute("GRANT EXECUTE ON FUNCTION admission.transition_application(uuid,uuid,uuid,bigint,text) TO " + role);
        admin.execute("""
            GRANT EXECUTE ON FUNCTION admission.reserve_application_seat(uuid,uuid,uuid,bigint),
                admission.enroll_approved_application(uuid,uuid,uuid,bigint,text,date) TO
            """ + role);
        admin.execute("GRANT USAGE ON SCHEMA platform, admission, finance TO " + role);
        admin.execute("""
            GRANT INSERT (tenant_id,id,branch_id,group_id,application_no,applicant_name,status)
            ON admission.application TO
            """ + role);
        admin.execute("""
            GRANT EXECUTE ON FUNCTION platform.active_runtime_tenant(),
            platform.request_tenant_provisioning(text,text,text,bytea,text,text), platform.activate_tenant(text,text,uuid),
            platform.bootstrap_first_administrator(text,text,uuid,text) TO
            """ + role);
        admin.execute("GRANT EXECUTE ON FUNCTION iam.accept_admin_invitation(uuid,text,text,text), "
            + "iam.reissue_expired_admin_invitation(uuid) TO " + role);
        admin.execute("CREATE ROLE etutor_ci_invitation_dispatch NOLOGIN");
        admin.execute("GRANT USAGE ON SCHEMA iam TO etutor_ci_invitation_dispatch");
        admin.execute("GRANT EXECUTE ON FUNCTION iam.pending_admin_invitation_email(uuid) TO etutor_ci_invitation_dispatch");
        admin.execute("GRANT INSERT ON iam.admin_invitation, academic.academic_year, academic.program, academic.learning_group TO " + role);
        admin.execute("GRANT INSERT (tenant_id, membership_id, branch_id) ON iam.branch_grant TO " + role);
        admin.execute("GRANT SELECT (tenant_id,id) ON academic.academic_year, academic.program TO " + role);
        UUID member = admin.queryForObject("SELECT id FROM iam.membership WHERE tenant_id=? AND issuer=? AND subject=?",
            UUID.class, tenant, ISSUER, SUBJECT);
        UUID memberRole = admin.queryForObject("SELECT role_id FROM iam.membership_role WHERE tenant_id=? AND membership_id=?",
            UUID.class, tenant, member);
        for (String permission : new String[]{"iam.admin.invite", "institution.branch.create", "academic.year.create",
                "academic.program.create", "academic.group.create", "admission.application.create", "admission.application.submit",
                "admission.application.review", "admission.application.approve",
                "admission.application.reserve", "admission.application.enroll", "finance.enrollment.initialize", "finance.offline_collection.record", "finance.offline_collection.approve",
                "finance.offline_collection.allocate", "finance.offline_collection.approve_allocation"}) {
            admin.update("INSERT INTO iam.role_permission VALUES (?,?,?)", tenant, memberRole, permission);
        }
        // The capacity probe revokes this grant to check replay authorization.
        admin.update("INSERT INTO iam.branch_grant VALUES (?,?,?)", tenant, member, branch);
        String base = URI.create(patchBase).resolve("/").toString();
        try (var client = HttpClient.newHttpClient()) {
            var provision = Map.of("slug", "onboarding-probe", "displayName", "Onboarding Probe");
            assertStatus(401, client, base, "v1/platform/tenants", null, "create", provision);
            assertStatus(403, client, base, "v1/platform/tenants", jwt, "create", provision);
            admin.update("INSERT INTO platform.provisioning_actor(issuer,subject) VALUES (?,?)", ISSUER, SUBJECT);
            var tenantBody = create(202, client, base, "v1/platform/tenants", jwt, "create", provision);
            assertEquals("PROVISIONING", tenantBody.required("status").asText());
            assertEquals(tenantBody, create(202, client, base, "v1/platform/tenants", otherTenant, "create", provision));
            assertStatus(409, client, base, "v1/platform/tenants", jwt, "create",
                Map.of("slug", "changed-slug", "displayName", "Other"));
            assertEquals("PROVISIONING", admin.queryForObject("SELECT status FROM platform.tenant WHERE id=?",
                String.class, UUID.fromString(tenantBody.required("tenantId").asText())));
            assertStatus(409, client, base, "v1/platform/tenants", jwt, "another", provision);
            UUID provisioned = UUID.fromString(tenantBody.required("tenantId").asText());
            String activation = "v1/platform/tenants/" + provisioned + "/activation";
            assertStatus(401, client, base, activation, null, "activation", Map.of());
            assertStatus(403, client, base, activation, jwt, "activation", Map.of());
            admin.update("UPDATE platform.provisioning_actor SET can_activate=true WHERE issuer=? AND subject=?", ISSUER, SUBJECT);
            assertStatus(400, client, base, "v1/platform/tenants/invalid/activation", jwt, "activation", Map.of());
            assertStatus(404, client, base, "v1/platform/tenants/" + UUID.randomUUID() + "/activation",
                jwt, "activation", Map.of());
            String bootstrap = "v1/platform/tenants/" + provisioned + "/first-admin-invitation";
            var firstAdmin = Map.of("email", "first-admin@example.invalid");
            assertStatus(403, client, base, bootstrap, jwt, "bootstrap", firstAdmin);
            admin.update("UPDATE platform.provisioning_actor SET can_bootstrap_admin=true WHERE issuer=? AND subject=?",
                ISSUER, SUBJECT);
            assertStatus(409, client, base, bootstrap, jwt, "bootstrap", firstAdmin);
            var active = assertStatus(200, client, base, activation, jwt, "activation", Map.of());
            assertEquals(provisioned.toString(), active.required("tenantId").asText());
            assertEquals("ACTIVE", active.required("status").asText());
            assertEquals(1, active.required("version").longValue());
            assertEquals(active, assertStatus(200, client, base, activation, otherTenant, "repeat", Map.of()));
            assertEquals(1L, admin.queryForObject("SELECT version FROM platform.tenant WHERE id=?", Long.class, provisioned));
            assertStatus(409, client, base, "v1/platform/tenants/" + tenant + "/first-admin-invitation",
                jwt, "bootstrap", firstAdmin);
            var bootstrapped = create(202, client, base, bootstrap, jwt, "bootstrap", firstAdmin);
            UUID firstInvitationId = UUID.fromString(bootstrapped.required("invitationId").asText());
            assertEquals(SUBJECT, admin.queryForObject("""
                SELECT bootstrap_subject FROM iam.admin_invitation WHERE tenant_id=? AND id=?
                """, String.class, provisioned, firstInvitationId));
            assertStatus(409, client, base, bootstrap, jwt, "bootstrap", Map.of("email", "someone@example.invalid"));
            String firstAdminToken = TenantJpaJdbcTransactionProbe.invitationToken(signer, provisioned, "first-admin@example.invalid");
            assertQueued(admin, provisioned, firstInvitationId);
            expire(admin, provisioned, firstInvitationId);
            bootstrapped = create(202, client, base, bootstrap, jwt, "bootstrap", firstAdmin);
            UUID replacementBootstrapId = UUID.fromString(bootstrapped.required("invitationId").asText());
            assertNotEquals(firstInvitationId, replacementBootstrapId);
            assertQueued(admin, provisioned, replacementBootstrapId);
            assertNull(dispatchAddress(url, user, password, provisioned, firstInvitationId));
            assertEquals("first-admin@example.invalid", dispatchAddress(url, user, password, provisioned, replacementBootstrapId));
            assertStatus(404, client, base, "v1/institution/admin-invitations/" + firstInvitationId + "/acceptance",
                firstAdminToken, "accept", Map.of());
            String firstAcceptance = "v1/institution/admin-invitations/" + replacementBootstrapId + "/acceptance";
            var firstMembership = create(200, client, base, firstAcceptance, firstAdminToken, "accept", Map.of());
            assertNull(dispatchAddress(url, user, password, provisioned, replacementBootstrapId));
            assertEquals("ACCEPTED", firstMembership.required("status").asText());
            assertEquals(bootstrapped, assertStatus(202, client, base, bootstrap, jwt, "bootstrap", firstAdmin));
            verifyBranchCreatorAccess(admin, source, role, client, base, firstAdminToken, jwt, provisioned,
                UUID.fromString(firstMembership.required("membershipId").asText()),
                TenantJpaJdbcTransactionProbe.checkerToken(signer, provisioned));
            admin.update("UPDATE platform.tenant SET status='SUSPENDED' WHERE id=?", provisioned);
            assertStatus(409, client, base, activation, jwt, "activation", Map.of());
            admin.update("UPDATE platform.provisioning_actor SET enabled=false WHERE issuer=? AND subject=?", ISSUER, SUBJECT);
            assertStatus(403, client, base, activation, jwt, "activation", Map.of());
            assertStatus(403, client, base, "v1/platform/tenants", jwt, "create", provision);

            var invite = Map.of("email", "admin@example.invalid");
            assertStatus(403, client, base, "v1/institution/admin-invitations", otherTenant, "create", invite);
            assertStatus(400, client, base, "v1/institution/admin-invitations", jwt, "create", Map.of("email", "bad"));
            var invited = create(202, client, base, "v1/institution/admin-invitations", jwt, "create", invite);
            assertEquals("PENDING", invited.required("status").asText());
            UUID invitation = UUID.fromString(invited.required("invitationId").asText());
            assertEquals(member, admin.queryForObject("SELECT invited_by FROM iam.admin_invitation WHERE tenant_id=? AND id=?",
                UUID.class, tenant, invitation));
            assertStatus(409, client, base, "v1/institution/admin-invitations", jwt, "different",
                Map.of("email", "ADMIN@example.invalid"));

            UUID adminRole = UUID.randomUUID();
            admin.update("INSERT INTO iam.role VALUES (?,?,'INSTITUTION_ADMIN')", tenant, adminRole);
            String acceptance = "v1/institution/admin-invitations/" + invitation + "/acceptance";
            assertStatus(403, client, base, acceptance, jwt, "accept", Map.of());
            assertStatus(404, client, base, acceptance, wrongEmail, "accept", Map.of());
            assertStatus(404, client, base, acceptance, inviteeOtherTenant, "accept", Map.of());
            assertQueued(admin, tenant, invitation);
            assertNull(dispatchAddress(url, user, password, provisioned, invitation));
            String reissue = "v1/institution/admin-invitations/" + invitation + "/reissue";
            assertStatus(409, client, base, reissue, jwt, "create", Map.of());
            expire(admin, tenant, invitation);
            assertStatus(409, client, base, acceptance, invitee, "accept", Map.of());
            assertNull(dispatchAddress(url, user, password, tenant, invitation));
            assertStatus(403, client, base, reissue, otherTenant, "create", Map.of());
            var replacement = create(202, client, base, reissue, jwt, "create", Map.of());
            UUID replacementId = UUID.fromString(replacement.required("invitationId").asText());
            assertNotEquals(invitation, replacementId);
            assertQueued(admin, tenant, replacementId);
            assertEquals("admin@example.invalid", dispatchAddress(url, user, password, tenant, replacementId));
            assertStatus(404, client, base, acceptance, invitee, "accept", Map.of());
            acceptance = "v1/institution/admin-invitations/" + replacementId + "/acceptance";
            var accepted = create(200, client, base, acceptance, invitee, "accept", Map.of());
            assertNull(dispatchAddress(url, user, password, tenant, replacementId));
            assertEquals("ACCEPTED", accepted.required("status").asText());
            UUID acceptedMember = UUID.fromString(accepted.required("membershipId").asText());
            assertEquals(1, admin.queryForObject("""
                SELECT count(*) FROM iam.membership_role
                WHERE tenant_id=? AND membership_id=? AND role_id=?
                """, Integer.class, tenant, acceptedMember, adminRole));
            assertEquals(acceptedMember, admin.queryForObject("""
                SELECT accepted_membership_id FROM iam.admin_invitation
                WHERE tenant_id=? AND id=? AND status='ACCEPTED'
                """, UUID.class, tenant, replacementId));
            admin.update("UPDATE iam.membership SET status='REVOKED' WHERE tenant_id=? AND id=?", tenant, acceptedMember);
            assertStatus(409, client, base, acceptance, invitee, "accept", Map.of());

            var branchInput = Map.of("code", "ONBOARD", "name", "Onboarding Branch");
            assertStatus(400, client, base, "v1/institution/branches", jwt, "create",
                Map.of("code", "EXTRA", "name", "Onboarding Branch", "tenantId", tenant));
            assertStatus(400, client, base, "v1/institution/branches", jwt, "create",
                Map.of("code", 123, "name", "Onboarding Branch"));
            var newBranch = create(201, client, base, "v1/institution/branches", jwt, "create", branchInput);
            assertEquals("ONBOARD", newBranch.required("code").asText());
            assertEquals("Onboarding Branch", newBranch.required("name").asText());
            assertEquals("ACTIVE", newBranch.required("status").asText());
            assertEquals(0, newBranch.required("version").intValue());
            UUID.fromString(newBranch.required("id").asText());
            assertStatus(409, client, base, "v1/institution/branches", jwt, "duplicate", branchInput);

            assertStatus(400, client, base, "v1/academic/academic-years", jwt, "create",
                Map.of("code", "BAD", "startsOn", "2028-09-01", "endsOn", "2028-01-01"));
            var year = create(201, client, base, "v1/academic/academic-years", jwt, "create",
                Map.of("code", "AY-28", "startsOn", "2028-01-01", "endsOn", "2028-12-31"));
            assertEquals("DRAFT", year.required("status").asText());
            var program = create(201, client, base, "v1/academic/programs", jwt, "create",
                Map.of("code", "SCHOOL-28", "name", "School", "kind", "SCHOOL"));
            assertStatus(400, client, base, "v1/academic/programs", jwt, "bad-kind",
                Map.of("code", "BAD", "name", "Invalid", "kind", "OTHER"));
            var groupInput = Map.of("branchId", branch, "yearId", year.required("id").asText(),
                "programId", program.required("id").asText(), "code", "ONBOARD", "capacity", 12);
            var group = create(201, client, base, "v1/academic/learning-groups", jwt, "create", groupInput);
            assertEquals(12, admin.queryForObject("SELECT capacity FROM academic.learning_group WHERE tenant_id=? AND id=?",
                Integer.class, tenant, UUID.fromString(group.required("id").asText())));
            assertStatus(404, client, base, "v1/academic/learning-groups", jwt, "missing",
                Map.of("branchId", branch, "yearId", UUID.randomUUID(),
                    "programId", program.required("id").asText(), "code", "MISSING", "capacity", 12));
            admin.update("DELETE FROM iam.branch_grant WHERE tenant_id=? AND branch_id=? AND membership_id=?", tenant, branch, member);
            assertStatus(404, client, base, "v1/academic/learning-groups", jwt, "create", groupInput);
            admin.update("UPDATE platform.tenant SET status='SUSPENDED' WHERE id=?", tenant);
            assertStatus(403, client, base, "v1/institution/branches", jwt, "create", branchInput);
            admin.update("UPDATE platform.tenant SET status='ACTIVE' WHERE id=?", tenant);
        }
    }

    private static void verifyBranchCreatorAccess(JdbcTemplate admin, DriverManagerDataSource source, String role, HttpClient client,
            String base, String firstAdmin, String otherTenantAdmin, UUID tenant, UUID membership, String checker) throws Exception {
        String path = "v1/institution/branches";
        var input = Map.of("code", "FIRST", "name", "First Branch");
        admin.execute("REVOKE INSERT (tenant_id, membership_id, branch_id) ON iam.branch_grant FROM " + role);
        try {
            assertStatus(403, client, base, path, firstAdmin, "first-branch", input);
            assertEquals(0, admin.queryForObject("SELECT count(*) FROM institution.branch WHERE tenant_id=?",
                Integer.class, tenant));
            assertEquals(0, admin.queryForObject("""
                SELECT count(*) FROM integration.idempotency_request WHERE tenant_id=? AND idempotency_key='first-branch'
                """, Integer.class, tenant));
        } finally {
            admin.execute("GRANT INSERT (tenant_id, membership_id, branch_id) ON iam.branch_grant TO " + role);
        }

        var first = create(201, client, base, path, firstAdmin, "first-branch", input);
        UUID branch = UUID.fromString(first.required("id").asText());
        assertEquals("ACTIVE", first.required("status").asText());
        assertEquals(1, admin.queryForObject("""
            SELECT count(*) FROM iam.branch_grant WHERE tenant_id=? AND membership_id=? AND branch_id=?
            """, Integer.class, tenant, membership, branch));
        assertEquals(1, admin.queryForObject("SELECT count(*) FROM iam.branch_grant WHERE branch_id=?",
            Integer.class, branch));

        var year = create(201, client, base, "v1/academic/academic-years", firstAdmin, "first-year",
            Map.of("code", "AY-29", "startsOn", "2029-01-01", "endsOn", "2029-12-31"));
        var program = create(201, client, base, "v1/academic/programs", firstAdmin, "first-program",
            Map.of("code", "PRIMARY", "name", "Primary School", "kind", "SCHOOL"));
        var group = create(201, client, base, "v1/academic/learning-groups", firstAdmin, "first-group",
            Map.of("branchId", branch, "yearId", year.required("id").asText(),
                "programId", program.required("id").asText(), "code", "GRADE-1", "capacity", 10));

        String capacity = "v1/academic/learning-groups/" + group.required("id").asText() + "/capacity";
        var patch = Map.of("capacity", 11, "expectedCapacity", 10, "expectedRevision", 0);
        assertStatus(404, client, base, "PATCH", capacity, otherTenantAdmin, "first-capacity", patch);
        assertEquals(11, assertStatus(200, client, base, "PATCH", capacity, firstAdmin, "first-capacity", patch)
            .required("capacity").intValue());

        String applications = "v1/admissions/applications";
        String groupId = group.required("id").asText();
        var applicationInput = Map.of("branchId", branch, "groupId", groupId,
            "applicationNo", "APP-FIRST", "applicantName", "Synthetic applicant");
        assertStatus(401, client, base, applications, null, "application", applicationInput);
        assertStatus(403, client, base, applications, firstAdmin, "application", applicationInput);
        admin.update("""
            INSERT INTO iam.role_permission (tenant_id, role_id, permission_code)
            SELECT tenant_id,id,'admission.application.create'
            FROM iam.role WHERE tenant_id=? AND code='INSTITUTION_ADMIN'
            """, tenant);
        assertStatus(404, client, base, applications, otherTenantAdmin, "application", applicationInput);
        assertStatus(404, client, base, applications, firstAdmin, "missing-group",
            Map.of("branchId", branch, "groupId", UUID.randomUUID(),
                   "applicationNo", "MISSING", "applicantName", "Synthetic applicant"));
        assertStatus(400, client, base, applications, firstAdmin, "bad-name",
            Map.of("branchId", branch, "groupId", groupId, "applicationNo", "BAD", "applicantName", " "));
        var application = create(201, client, base, applications, firstAdmin, "application", applicationInput);
        assertEquals("APP-FIRST", application.required("applicationNo").asText());
        assertEquals("DRAFT", application.required("status").asText());
        assertEquals(0, application.required("version").longValue());
        assertFalse(application.has("applicantName"));
        assertStatus(409, client, base, applications, firstAdmin, "duplicate-number", applicationInput);
        assertStatus(409, client, base, applications, firstAdmin, "application",
            Map.of("branchId", branch, "groupId", groupId, "applicationNo", "CHANGED", "applicantName", "Synthetic applicant"));
        assertEquals(1, admin.queryForObject("SELECT count(*) FROM admission.application WHERE tenant_id=?",
            Integer.class, tenant));
        UUID applicationId = UUID.fromString(application.required("id").asText());
        verifyAdmissionDecisions(admin, client, base, firstAdmin, otherTenantAdmin, tenant, branch, applicationId);
        assertEquals(0, admin.queryForObject("SELECT count(*) FROM admission.seat_reservation WHERE tenant_id=?",
            Integer.class, tenant));

        AdmissionEnrollmentProbe.verify(admin, source, client, base, firstAdmin, otherTenantAdmin,
            tenant, branch, UUID.fromString(groupId), applicationId, checker);
        admin.update("DELETE FROM iam.branch_grant WHERE tenant_id=? AND membership_id=? AND branch_id=?",
            tenant, membership, branch);
        assertEquals(first, assertStatus(201, client, base, path, firstAdmin, "first-branch", input));
        assertStatus(404, client, base, "PATCH", capacity, firstAdmin, "first-capacity", patch);
        assertStatus(404, client, base, applications, firstAdmin, "application", applicationInput);
        assertStatus(404, client, base, applications + "/" + applicationId + "/approval", firstAdmin, "decide",
            Map.of("branchId", branch, "expectedVersion", 2));
        assertEquals(0, admin.queryForObject("""
            SELECT count(*) FROM iam.branch_grant WHERE tenant_id=? AND branch_id=? AND membership_id=?
            """, Integer.class, tenant, branch, membership));
    }

    private static void verifyAdmissionDecisions(JdbcTemplate admin, HttpClient client, String base, String firstAdmin,
            String otherTenant, UUID tenant, UUID branch, UUID application) throws Exception {
        String path = "v1/admissions/applications/" + application;
        var draft = Map.of("branchId", branch, "expectedVersion", 0);
        assertStatus(401, client, base, path + "/submission", null, "decide", draft);
        assertStatus(403, client, base, path + "/submission", firstAdmin, "decide", draft);
        admin.update("""
            INSERT INTO iam.role_permission (tenant_id, role_id, permission_code)
            SELECT r.tenant_id,r.id,p.permission
            FROM iam.role r CROSS JOIN (VALUES
                ('admission.application.submit'),('admission.application.review'),('admission.application.approve')
            ) AS p(permission)
            WHERE r.tenant_id=? AND r.code='INSTITUTION_ADMIN'
            """, tenant);
        assertStatus(404, client, base, path + "/submission", otherTenant, "decide", draft);
        var otherBranch = create(201, client, base, "v1/institution/branches", firstAdmin, "second-branch",
            Map.of("code", "SECOND", "name", "Second Branch"));
        assertStatus(404, client, base, path + "/submission", firstAdmin, "wrong-branch",
            Map.of("branchId", otherBranch.required("id").asText(), "expectedVersion", 0));
        assertStatus(409, client, base, path + "/approval", firstAdmin, "early", draft);
        var submitted = create(200, client, base, path + "/submission", firstAdmin, "decide", draft);
        assertEquals("SUBMITTED", submitted.required("status").asText());
        assertEquals(1, submitted.required("version").longValue());

        var submittedVersion = Map.of("branchId", branch, "expectedVersion", 1);
        assertStatus(409, client, base, path + "/approval", firstAdmin, "early", submittedVersion);
        assertStatus(409, client, base, path + "/review", firstAdmin, "stale", draft);
        var reviewed = create(200, client, base, path + "/review", firstAdmin, "decide", submittedVersion);
        assertEquals("REVIEW", reviewed.required("status").asText());
        assertEquals(2, reviewed.required("version").longValue());

        var reviewedVersion = Map.of("branchId", branch, "expectedVersion", 2);
        assertStatus(404, client, base, path + "/approval", otherTenant, "decide", reviewedVersion);
        var approved = create(200, client, base, path + "/approval", firstAdmin, "decide", reviewedVersion);
        assertEquals("APPROVED", approved.required("status").asText());
        assertEquals(3, approved.required("version").longValue());
        assertStatus(409, client, base, path + "/approval", firstAdmin, "decide",
            Map.of("branchId", branch, "expectedVersion", 3));
        assertEquals(submitted, assertStatus(200, client, base, path + "/submission", firstAdmin, "decide", draft));
        assertEquals(1, admin.queryForObject("""
            SELECT count(*) FROM integration.outbox
            WHERE tenant_id=? AND aggregate_id=? AND aggregate_version=3 AND event_type='AdmissionApproved'
              AND payload->>'branchId'=? AND NOT jsonb_exists(payload, 'applicantName')
            """,
            Integer.class, tenant, application, branch.toString()));
    }

    private static void assertQueued(JdbcTemplate admin, UUID tenant, UUID invitation) {
        assertEquals(1, admin.queryForObject("""
            SELECT count(*) FROM integration.outbox
            WHERE tenant_id=? AND event_id=? AND aggregate_id=event_id AND schema_version=1
              AND event_type='AdminInvitationDeliveryRequested'
              AND payload=jsonb_build_object('invitationId', event_id)
            """, Integer.class, tenant, invitation));
    }

    private static void expire(JdbcTemplate admin, UUID tenant, UUID invitation) {
        admin.update("UPDATE iam.admin_invitation SET created_at=clock_timestamp()-interval '8 days' WHERE tenant_id=? AND id=?",
            tenant, invitation);
    }

    private static String dispatchAddress(String url, String user, String password, UUID tenant, UUID invitation)
            throws Exception {
        try (var connection = DriverManager.getConnection(url, user, password)) {
            connection.setAutoCommit(false);
            try (var role = connection.createStatement();
                 var scope = connection.prepareStatement("SELECT set_config('app.tenant_id', ?, true)");
                 var dispatch = connection.prepareStatement("SELECT iam.pending_admin_invitation_email(?)")) {
                role.execute("SET LOCAL ROLE etutor_ci_invitation_dispatch");
                scope.setString(1, tenant.toString());
                scope.execute();
                dispatch.setObject(1, invitation);
                try (var rows = dispatch.executeQuery()) {
                    assertTrue(rows.next());
                    return rows.getString(1);
                }
            } finally {
                connection.rollback();
            }
        }
    }

    static JsonNode create(int status, HttpClient client, String base, String path, String jwt, String key,
            Map<String, ?> input) throws Exception {
        var original = assertStatus(status, client, base, path, jwt, key, input);
        assertEquals(original, assertStatus(status, client, base, path, jwt, key, input), "Replay must preserve the response");
        return original;
    }

    static JsonNode assertStatus(int status, HttpClient client, String base, String path, String jwt,
            String key, Map<String, ?> input) throws Exception {
        return assertStatus(status, client, base, "POST", path, jwt, key, input);
    }

    static JsonNode assertStatus(int status, HttpClient client, String base, String method, String path,
            String jwt, String key, Map<String, ?> input) throws Exception {
        var request = HttpRequest.newBuilder(URI.create(base + path)).timeout(Duration.ofSeconds(25))
            .header("Content-Type", "application/json").header("Idempotency-Key", key)
            .method(method, HttpRequest.BodyPublishers.ofString(JSON.writeValueAsString(input)));
        if (jwt != null) {
            request.header("Authorization", "Bearer " + jwt);
        }
        var response = client.send(request.build(), HttpResponse.BodyHandlers.ofString());
        assertEquals(status, response.statusCode(), response.body());
        var body = JSON.readTree(response.body());
        if (status >= 400) {
            assertTrue(response.headers().firstValue("Content-Type").orElse("").startsWith("application/problem+json"));
            assertEquals(status, body.required("status").intValue());
        }
        return body;
    }
}
