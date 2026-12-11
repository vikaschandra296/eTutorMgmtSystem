package com.etutor.admission;

import com.etutor.onboarding.OnboardingWrites;
import java.sql.SQLException;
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
                    for (Throwable cause = failure; cause != null; cause = cause.getCause()) {
                        if (cause instanceof SQLException sql) {
                            if ("P0002".equals(sql.getSQLState())) {
                                throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Admission application unavailable.");
                            }
                            if ("23514".equals(sql.getSQLState())) {
                                throw new ResponseStatusException(HttpStatus.CONFLICT, "Admission status or version has changed.");
                            }
                        }
                    }
                    throw failure;
                }
            }, Transitioned::id, branch);
    }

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
