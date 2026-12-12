package com.etutor.student;

import com.etutor.onboarding.OnboardingWrites;
import com.etutor.shared.persistence.TenantTransactionRunner;
import com.etutor.shared.security.AuthenticatedActorResolver;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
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
public class AttendanceService {
    private final JdbcTemplate jdbc;
    private final TenantTransactionRunner transactions;
    private final AuthenticatedActorResolver actors;
    private final OnboardingWrites writes;
    private final ObjectMapper mapper;

    public AttendanceService(JdbcTemplate jdbc, TenantTransactionRunner transactions,
            AuthenticatedActorResolver actors, OnboardingWrites writes, ObjectMapper mapper) {
        this.jdbc = jdbc;
        this.transactions = transactions;
        this.actors = actors;
        this.writes = writes;
        this.mapper = mapper;
    }

    public record Saved(UUID groupId, int saved) {}

    public List<JsonNode> register(Authentication auth, UUID branch, UUID group, java.time.LocalDate date) {
        var actor = actors.resolve(auth);
        try {
            return transactions.executeAuthorizedRead(actors.tenantId(auth), () -> jdbc.query(
                "SELECT value::text FROM jsonb_array_elements(student.attendance_register(?,?,?,?,?))",
                (rs, n) -> {
                    try {
                        return mapper.readTree(rs.getString(1));
                    } catch (java.io.IOException error) {
                        throw new IllegalStateException("Invalid register", error);
                    }
                }, actor.issuer(), actor.subject(), branch, group, date));
        } catch (RuntimeException error) {
            for (Throwable cause = error; cause != null; cause = cause.getCause()) {
                if (cause instanceof SQLException sql) {
                    if ("23503".equals(sql.getSQLState())) throw unavailable();
                    if ("42501".equals(sql.getSQLState())) {
                        throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Enrollment permission required.");
                    }
                }
            }
            throw error;
        }
    }

    public Saved save(Authentication auth, String key, UUID branch, UUID group, java.time.LocalDate date, JsonNode marks) {
        String payload = marks.toString();
        return writes.markAttendance(auth, key, branch, group, List.of(branch, group, date.toString(), payload), Saved.class,
            (tenant, member) -> new Saved(group, jdbc.queryForObject(
                "SELECT student.mark_attendance(?,?,?,?,?::jsonb)", Integer.class,
                member, branch, group, date, payload)), Saved::groupId);
    }

    private static ResponseStatusException unavailable() {
        return new ResponseStatusException(HttpStatus.NOT_FOUND, "Group or branch unavailable.");
    }
}
