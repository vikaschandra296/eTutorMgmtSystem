package com.etutor.admission;

import com.etutor.onboarding.OnboardingWrites;
import java.sql.SQLException;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.UUID;
import org.springframework.context.annotation.Profile;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.Authentication;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

@Service
@Profile("runtime-db")
public class AdmissionApplicationCommands {
    private final OnboardingWrites writes;
    private final JdbcTemplate jdbc;

    public AdmissionApplicationCommands(OnboardingWrites writes, JdbcTemplate jdbc) {
        this.writes = writes;
        this.jdbc = jdbc;
    }

    public Created create(Authentication actor, String key, UUID branch, UUID group,
            String applicationNo, String applicantName) {
        return writes.executeForBranch(actor, key, "admission.application.create",
            List.of(branch, group, applicationNo, applicantName), Created.class, 201, (tenant, membership) -> {
                UUID id = UUID.randomUUID();
                int created = jdbc.update("""
                    INSERT INTO admission.application
                        (tenant_id,id,branch_id,group_id,application_no,applicant_name,status)
                    SELECT tenant_id, ?, branch_id, id, ?, ?, 'DRAFT'
                    FROM academic.learning_group WHERE tenant_id=? AND branch_id=? AND id=?
                    """, id, applicationNo, applicantName, tenant, branch, group);
                if (created != 1) {
                    throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Learning group unavailable.");
                }
                return new Created(id, applicationNo, "DRAFT", 0L);
            }, Created::id, branch);
    }

    public Transitioned transition(Authentication actor, String key, UUID branch, UUID application,
            long expectedVersion, Decision decision) {
        return writes.executeForBranch(actor, key, decision.permission,
            List.of(branch, application, expectedVersion), Transitioned.class, 200, (tenant, membership) -> {
                try {
                    long version = jdbc.queryForObject("SELECT admission.transition_application(?, ?, ?, ?, ?)",
                        Long.class, application, branch, membership, expectedVersion, decision.status);
                    return new Transitioned(application, decision.status, version);
                } catch (RuntimeException failure) {
                    throw stateError(failure, "Admission status or version has changed.");
                }
            }, Transitioned::id, branch);
    }

    public Reservation reserve(Authentication actor, String key, UUID branch, UUID application, long version) {
        return writes.executeForBranch(actor, key, "admission.application.reserve", List.of(branch, application, version),
            Reservation.class, 200, (tenant, membership) -> {
                try {
                    var expiry = jdbc.queryForObject("SELECT admission.reserve_application_seat(?, ?, ?, ?)",
                        OffsetDateTime.class, application, branch, membership, version);
                    return new Reservation(application, "HELD", expiry);
                } catch (RuntimeException failure) {
                    throw stateError(failure, "Admission prerequisites are not met.");
                }
            }, Reservation::applicationId, branch);
    }

    public Enrollment enroll(Authentication actor, String key, UUID branch, UUID application,
            long version, String studentNo, LocalDate startsOn) {
        return writes.executeForBranch(actor, key, "admission.application.enroll",
            List.of(branch, application, version, studentNo, startsOn), Enrollment.class, 202, (tenant, membership) -> {
                try {
                    return jdbc.queryForObject("SELECT * FROM admission.enroll_approved_application(?, ?, ?, ?, ?, ?)",
                        (rows, row) -> new Enrollment(application, rows.getObject("enrollment_id", UUID.class),
                            rows.getObject("student_id", UUID.class), "ENROLLING", rows.getLong("application_version")),
                        application, branch, membership, version, studentNo, startsOn);
                } catch (RuntimeException failure) {
                    throw stateError(failure, "Admission prerequisites are not met.");
                }
            }, Enrollment::enrollmentId, branch);
    }

    public FeeInitialization initializeFees(Authentication actor, String key, UUID branch, UUID application,
            long version, UUID structure) {
        return writes.executeForBranch(actor, key, "finance.enrollment.initialize",
            List.of(branch, application, version, structure), FeeInitialization.class, 200, (tenant, membership) -> {
                try {
                    return jdbc.queryForObject("SELECT * FROM finance.initialize_enrollment_fees(?, ?, ?, ?, ?)",
                        (rows, row) -> new FeeInitialization(application, rows.getObject("enrollment_id", UUID.class),
                            rows.getObject("fee_account_id", UUID.class), rows.getInt("demand_count"),
                            "ENROLLED", rows.getLong("application_version")),
                        application, branch, membership, version, structure);
                } catch (RuntimeException failure) {
                    throw stateError(failure, "Enrollment or fee structure prerequisites are not met.");
                }
            }, FeeInitialization::feeAccountId, branch);
    }

    public record FeeInitialization(UUID applicationId, UUID enrollmentId, UUID feeAccountId,
                                    int demandCount, String status, long version) {}

    private static RuntimeException stateError(RuntimeException failure, String conflict) {
        for (Throwable cause = failure; cause != null; cause = cause.getCause()) {
            if (cause instanceof SQLException sql && sql.getSQLState() != null) {
                return switch (sql.getSQLState()) {
                    case "P0002" -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Requested admission resource unavailable.");
                    case "23514" -> new ResponseStatusException(HttpStatus.CONFLICT, conflict);
                    default -> failure;
                };
            }
        }
        return failure;
    }

    public record Reservation(UUID applicationId, String status, OffsetDateTime expiresAt) {}

    public record Enrollment(UUID applicationId, UUID enrollmentId, UUID studentId, String status, long version) {}

    public enum Decision {
        SUBMIT("admission.application.submit", "SUBMITTED"),
        REVIEW("admission.application.review", "REVIEW"),
        APPROVE("admission.application.approve", "APPROVED");

        private final String permission;
        private final String status;

        Decision(String permission, String status) {
            this.permission = permission;
            this.status = status;
        }
    }

    public record Transitioned(UUID id, String status, long version) {}

    public record Created(UUID id, String applicationNo, String status, long version) {}
}
