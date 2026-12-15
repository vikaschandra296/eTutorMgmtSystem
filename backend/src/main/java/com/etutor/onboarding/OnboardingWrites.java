package com.etutor.onboarding;

import com.etutor.shared.persistence.TenantTransactionRunner;
import com.etutor.shared.security.AuthenticatedActorResolver;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.sql.SQLException;
import java.util.List;
import java.util.UUID;
import java.util.function.BiFunction;
import org.springframework.context.annotation.Profile;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.Authentication;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

@Service
@Profile("runtime-db")
public class OnboardingWrites {
    private final TenantTransactionRunner transactions;
    private final AuthenticatedActorResolver actors;
    private final JdbcTemplate jdbc;
    private final ObjectMapper json;

    public OnboardingWrites(TenantTransactionRunner transactions, AuthenticatedActorResolver actors,
            JdbcTemplate jdbc, ObjectMapper json) {
        this.transactions = transactions;
        this.actors = actors;
        this.jdbc = jdbc;
        this.json = json;
    }

    public record Receipt(UUID id, String status) {}
    public record Created(UUID id) {}
    public record Provisioning(UUID tenantId, String status) {}
    public record Invitation(UUID invitationId, String status) {}

    @Transactional
    public Provisioning provision(Authentication authentication, String key, String slug, String name) {
        var actor = actors.resolve(authentication);
        try {
            UUID id = jdbc.queryForObject("""
                SELECT platform.request_tenant_provisioning(?, ?, ?, ?, ?, ?)
                """, UUID.class, actor.issuer(), actor.subject(), key, hash(List.of(slug, name)), slug, name);
            return new Provisioning(id, "PROVISIONING");
        } catch (RuntimeException failure) {
            throw translate(failure);
        }
    }

    public record Activation(UUID tenantId, String status, long version) {}

    @Transactional
    public Activation activate(Authentication authentication, UUID tenantId) {
        var actor = actors.resolve(authentication);
        try {
            long version = jdbc.queryForObject("SELECT platform.activate_tenant(?, ?, ?)",
                Long.class, actor.issuer(), actor.subject(), tenantId);
            return new Activation(tenantId, "ACTIVE", version);
        } catch (RuntimeException failure) {
            throw switch (sqlState(failure)) {
                case "P0002" -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Tenant unavailable.");
                case "23514" -> new ResponseStatusException(HttpStatus.CONFLICT, "Tenant is not eligible for activation.");
                default -> translate(failure);
            };
        }
    }

    public record Bootstrap(UUID invitationId) {}

    @Transactional
    public Bootstrap bootstrapAdministrator(Authentication authentication, UUID tenant, String email) {
        var actor = actors.resolve(authentication);
        try {
            UUID invitation = jdbc.queryForObject("SELECT platform.bootstrap_first_administrator(?, ?, ?, ?)",
                UUID.class, actor.issuer(), actor.subject(), tenant, email);
            return new Bootstrap(invitation);
        } catch (RuntimeException failure) {
            throw switch (sqlState(failure)) {
                case "P0002" -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Tenant unavailable.");
                case "22023" -> new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid administrator recipient.");
                case "23514" -> conflict();
                default -> translate(failure);
            };
        }
    }

    public Invitation invite(Authentication auth, String key, String email) {
        return execute(auth, key, "iam.admin.invite", List.of(email), Invitation.class, 202, (tenant, member) -> {
            UUID id = UUID.randomUUID();
            jdbc.update("INSERT INTO iam.admin_invitation (tenant_id,id,invited_by,email) VALUES (?,?,?,?)",
                tenant, id, member, email);
            return new Invitation(id, "PENDING");
        }, Invitation::invitationId);
    }

    public Invitation reissueInvitation(Authentication auth, String key, UUID invitation) {
        return execute(auth, key, "iam.admin.invite", List.of(invitation), Invitation.class, 202,
            (tenant, member) -> {
                try {
                    return new Invitation(jdbc.queryForObject("SELECT iam.reissue_expired_admin_invitation(?)",
                        UUID.class, invitation), "PENDING");
                } catch (RuntimeException failure) {
                    throw switch (sqlState(failure)) {
                        case "P0002" -> unavailable();
                        case "23514" -> conflict();
                        default -> failure;
                    };
                }
            }, Invitation::invitationId, null, "iam.admin.invite.reissue");
    }

    public record Acceptance(UUID membershipId, String status) {}

    public Acceptance acceptInvitation(Authentication authentication, UUID invitation) {
        var actor = actors.resolve(authentication);
        var claims = ((JwtAuthenticationToken) authentication).getToken().getClaims();
        if (!Boolean.TRUE.equals(claims.get("email_verified"))
                || !(claims.get("email") instanceof String email) || email.isBlank()
                || email.indexOf(0) >= 0 || email.codePointCount(0, email.length()) > 254) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Verified email required.");
        }
        UUID tenant = actors.tenantId(authentication);
        for (int attempt = 1; ; attempt++) {
            try {
                return transactions.executeAuthorizedWrite(tenant, () -> new Acceptance(
                    jdbc.queryForObject("SELECT iam.accept_admin_invitation(?, ?, ?, ?)",
                        UUID.class, invitation, actor.issuer(), actor.subject(), email), "ACCEPTED"));
            } catch (RuntimeException failure) {
                String state = sqlState(failure);
                if (attempt < 3 && List.of("40001", "40P01").contains(state)) {
                    continue;
                }
                throw switch (state) {
                    case "P0002" -> unavailable();
                    case "23514", "40001", "40P01" -> conflict();
                    default -> translate(failure);
                };
            }
        }
    }

    public Receipt createYear(Authentication auth, String key, String code, java.time.LocalDate starts,
            java.time.LocalDate ends) {
        return execute(auth, key, "academic.year.create", List.of(code, starts, ends), Receipt.class, 201,
            (tenant, member) -> {
                UUID id = UUID.randomUUID();
                jdbc.update("""
                    INSERT INTO academic.academic_year (tenant_id,id,code,starts_on,ends_on,status)
                    VALUES (?,?,?,?,?,'DRAFT')
                    """, tenant, id, code, starts, ends);
                return new Receipt(id, "DRAFT");
            }, Receipt::id);
    }

    public Created createProgram(Authentication auth, String key, String code, String name, String kind) {
        return execute(auth, key, "academic.program.create", List.of(code, name, kind), Created.class, 201,
            (tenant, member) -> {
                UUID id = UUID.randomUUID();
                jdbc.update("INSERT INTO academic.program (tenant_id,id,code,name,kind) VALUES (?,?,?,?,?)",
                    tenant, id, code, name, kind);
                return new Created(id);
            }, Created::id);
    }

    public Created createGroup(Authentication auth, String key, UUID branch, UUID year, UUID program,
            String code, int capacity) {
        return executeForBranch(auth, key, "academic.group.create", List.of(branch, year, program, code, capacity),
            Created.class, 201, (tenant, member) -> {
                UUID id = UUID.randomUUID();
                int inserted = jdbc.update("""
                    INSERT INTO academic.learning_group (tenant_id,id,branch_id,year_id,program_id,code,capacity)
                    SELECT b.tenant_id, ?, b.branch_id, y.id, p.id, ?, ?
                    FROM iam.branch_grant b JOIN academic.academic_year y ON y.tenant_id = b.tenant_id
                    JOIN academic.program p ON p.tenant_id = b.tenant_id
                    WHERE b.tenant_id = ? AND b.membership_id = ? AND b.branch_id = ? AND y.id = ? AND p.id = ?
                    """, id, code, capacity, tenant, member, branch, year, program);
                if (inserted != 1) {
                    throw unavailable();
                }
                return new Created(id);
            }, Created::id, branch);
    }

    public <T> T execute(Authentication auth, String key, String permission, List<?> input, Class<T> resultType,
            int status, BiFunction<UUID, UUID, T> create, java.util.function.Function<T, UUID> resultId) {
        return execute(auth, key, permission, input, resultType, status, create, resultId, null, permission);
    }

    public <T> T executeForBranch(Authentication auth, String key, String permission, List<?> input, Class<T> resultType,
            int status, BiFunction<UUID, UUID, T> create, java.util.function.Function<T, UUID> resultId, UUID branch) {
        java.util.Objects.requireNonNull(branch, "Branch scope is required");
        return execute(auth, key, permission, input, resultType, status, create, resultId, branch, permission);
    }

    public <T> T updateStudentProfile(Authentication auth, String key, UUID branch, List<?> input, Class<T> type,
            BiFunction<UUID, UUID, T> update, java.util.function.Function<T, UUID> studentId) {
        return execute(auth, key, "admission.application.enroll", input, type, 200, update, studentId,
            java.util.Objects.requireNonNull(branch), "student.profile.update");
    }

    public <T> T markAttendance(Authentication auth, String key, UUID branch, UUID group, List<?> input, Class<T> type,
            BiFunction<UUID, UUID, T> update, java.util.function.Function<T, UUID> groupId) {
        return execute(auth, key, "admission.application.enroll", input, type, 200, update, groupId,
            java.util.Objects.requireNonNull(branch), "attendance.mark",
            new TeachingScope("attendance", "MARK", group, null));
    }

    private record TeachingScope(String domain, String action, UUID target, String payload) {}

    public <T> T changeTeachingWork(Authentication auth, String key, UUID branch, String domain, String action,
            UUID target, String payload, Class<T> type, BiFunction<UUID, UUID, T> update,
            java.util.function.Function<T, UUID> resultId) {
        String permission = switch (domain) {
            case "exam" -> "academic.exam.manage";
            case "homework" -> "academic.homework.manage";
            default -> throw new IllegalArgumentException("Unsupported teaching domain");
        };
        return execute(auth, key, permission, List.of(branch, payload), type, 200, update, resultId, branch,
            permission, new TeachingScope(domain, action, target, payload));
    }

    private <T> T execute(Authentication auth, String key, String permission, List<?> input, Class<T> resultType,
            int status, BiFunction<UUID, UUID, T> create, java.util.function.Function<T, UUID> resultId,
            UUID branch, String operation) {
        return execute(auth, key, permission, input, resultType, status, create, resultId, branch, operation, null);
    }

    private <T> T execute(Authentication auth, String key, String permission, List<?> input, Class<T> resultType,
            int status, BiFunction<UUID, UUID, T> create, java.util.function.Function<T, UUID> resultId,
            UUID branch, String operation, TeachingScope teaching) {
        var actor = actors.resolve(auth);
        UUID tenant = actors.tenantId(auth);
        byte[] fingerprint = hash(input);
        for (int attempt = 1; ; attempt++) {
            try {
                return transactions.executeAuthorizedWrite(tenant, () -> {
                    UUID member = jdbc.query("""
                        SELECT m.id FROM iam.membership m
                        WHERE m.tenant_id = ? AND m.issuer = ? AND m.subject = ? AND m.status = 'ACTIVE'
                          AND platform.active_runtime_tenant()
                          AND EXISTS (
                              SELECT 1 FROM iam.membership_role mr JOIN iam.role_permission rp
                                ON rp.tenant_id = mr.tenant_id AND rp.role_id = mr.role_id
                              WHERE mr.tenant_id = m.tenant_id AND mr.membership_id = m.id AND (rp.permission_code = ? OR (? AND rp.permission_code = 'academic.teacher.work'))
                          )
                        """, rows -> rows.next() ? rows.getObject(1, UUID.class) : null,
                        tenant, actor.issuer(), actor.subject(), permission, teaching != null);
                    if (member == null) {
                        throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Setup permission required.");
                    }
                    if (branch != null && !Boolean.TRUE.equals(jdbc.queryForObject("""
                        SELECT EXISTS (SELECT 1 FROM iam.branch_grant WHERE tenant_id=? AND membership_id=? AND branch_id=?)
                        """, Boolean.class, tenant, member, branch))) {
                        throw unavailable();
                    }
                    if (teaching != null && !Boolean.TRUE.equals(jdbc.queryForObject(
                            "SELECT academic.teaching_command(?,?,?,?,?,?::jsonb)", Boolean.class,
                            member, branch, teaching.domain(), teaching.action(), teaching.target(), teaching.payload()))) {
                        throw unavailable();
                    }
                    int claimed = jdbc.update("""
                        INSERT INTO integration.idempotency_request (tenant_id,actor_id,operation,idempotency_key,request_hash)
                        VALUES (?,?,?,?,?) ON CONFLICT (tenant_id,actor_id,operation,idempotency_key) DO NOTHING
                        """, tenant, member, operation, key, fingerprint);
                    if (claimed == 0) {
                        return jdbc.query("""
                            SELECT response_body::text FROM integration.idempotency_request
                            WHERE tenant_id=? AND actor_id=? AND operation=? AND idempotency_key=?
                              AND request_hash=? AND status='COMPLETED' AND response_body IS NOT NULL
                            """, rows -> {
                                if (!rows.next()) {
                                    throw conflict();
                                }
                                return decode(rows.getString(1), resultType);
                            }, tenant, member, operation, key, fingerprint);
                    }
                    T result = create.apply(tenant, member);
                    int completed = jdbc.update("""
                        UPDATE integration.idempotency_request
                        SET status='COMPLETED', resource_id=?, response_status=?, completed_at=clock_timestamp(),
                            response_body=CAST(? AS jsonb)
                        WHERE tenant_id=? AND actor_id=? AND operation=? AND idempotency_key=? AND status='IN_PROGRESS'
                        """, resultId.apply(result), status, encode(result), tenant, member, operation, key);
                    if (completed != 1) {
                        throw new IllegalStateException("Setup replay record was not completed");
                    }
                    return result;
                });
            } catch (RuntimeException failure) {
                if (List.of("40001", "40P01").contains(sqlState(failure))) {
                    if (attempt < 3) {
                        continue;
                    }
                    throw conflict();
                }
                throw translate(failure);
            }
        }
    }

    private byte[] hash(List<?> input) {
        try {
            return MessageDigest.getInstance("SHA-256")
                .digest(encode(input).getBytes(java.nio.charset.StandardCharsets.UTF_8));
        } catch (NoSuchAlgorithmException failure) {
            throw new IllegalStateException(failure);
        }
    }

    private String encode(Object value) {
        try {
            return json.writeValueAsString(value);
        } catch (JsonProcessingException failure) {
            throw new IllegalStateException("Could not serialize the setup request or result", failure);
        }
    }

    private <T> T decode(String value, Class<T> type) {
        try {
            return json.readValue(value, type);
        } catch (JsonProcessingException failure) {
            throw new IllegalStateException("Could not read the stored setup result", failure);
        }
    }

    private static RuntimeException translate(RuntimeException failure) {
        return switch (sqlState(failure)) {
            case "42501" -> new ResponseStatusException(HttpStatus.FORBIDDEN, "Setup permission required.");
            case "23505" -> conflict();
            case "23503" -> unavailable();
            default -> failure;
        };
    }

    private static String sqlState(Throwable failure) {
        for (Throwable cause = failure; cause != null; cause = cause.getCause()) {
            if (cause instanceof SQLException sql && sql.getSQLState() != null) {
                return sql.getSQLState();
            }
        }
        return "";
    }

    private static ResponseStatusException conflict() {
        return new ResponseStatusException(HttpStatus.CONFLICT, "Setup request conflicts with current data.");
    }

    private static ResponseStatusException unavailable() {
        return new ResponseStatusException(HttpStatus.NOT_FOUND, "Referenced setup resource unavailable.");
    }
}
