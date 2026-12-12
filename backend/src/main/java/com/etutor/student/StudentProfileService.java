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
public class StudentProfileService {
    private final JdbcTemplate jdbc;
    private final TenantTransactionRunner transactions;
    private final AuthenticatedActorResolver actors;
    private final OnboardingWrites writes;
    private final ObjectMapper mapper;

    public StudentProfileService(JdbcTemplate jdbc, TenantTransactionRunner transactions,
            AuthenticatedActorResolver actors, OnboardingWrites writes, ObjectMapper mapper) {
        this.jdbc = jdbc;
        this.transactions = transactions;
        this.actors = actors;
        this.writes = writes;
        this.mapper = mapper;
    }

    public record Saved(UUID studentId, long revision) {}

    public List<JsonNode> find(Authentication auth, UUID branch, String query, UUID after, UUID student) {
        var actor = actors.resolve(auth);
        try {
            return transactions.executeAuthorizedRead(actors.tenantId(auth), () -> jdbc.query(
                "SELECT value::text FROM jsonb_array_elements(student.find_profiles(?,?,?,?,?,?))",
                (rs, n) -> {
                    try {
                        return mapper.readTree(rs.getString(1));
                    } catch (java.io.IOException error) {
                        throw new IllegalStateException("Invalid profile data", error);
                    }
                }, actor.issuer(), actor.subject(), branch, query, after, student));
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

    public Saved update(Authentication auth, String key, UUID branch, UUID student, long revision,
            String name, String guardian, String phone) {
        return writes.updateStudentProfile(auth, key, branch,
            List.of(branch, student, revision, name, guardian, phone), Saved.class,
            (tenant, member) -> new Saved(student, jdbc.queryForObject(
                "SELECT student.save_profile(?,?,?,?,?,?,?)", Long.class, member, branch, student,
                revision, name, guardian, phone)), Saved::studentId);
    }

    private static ResponseStatusException unavailable() {
        return new ResponseStatusException(HttpStatus.NOT_FOUND, "Student or branch unavailable.");
    }
}
