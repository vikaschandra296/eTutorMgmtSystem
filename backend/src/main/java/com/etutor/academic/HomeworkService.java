package com.etutor.academic;

import com.etutor.onboarding.OnboardingWrites;
import com.etutor.shared.persistence.TenantTransactionRunner;
import com.etutor.shared.security.AuthenticatedActorResolver;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.SQLException;
import java.util.UUID;
import org.springframework.context.annotation.Profile;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.Authentication;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

@Service
@Profile("runtime-db")
public class HomeworkService {
    private final OnboardingWrites writes;
    private final JdbcTemplate jdbc;
    private final TenantTransactionRunner transactions;
    private final AuthenticatedActorResolver actors;
    private final ObjectMapper mapper;

    public HomeworkService(JdbcTemplate jdbc, TenantTransactionRunner transactions,
            AuthenticatedActorResolver actors, ObjectMapper mapper, OnboardingWrites writes) {
        this.writes = writes;
        this.jdbc = jdbc;
        this.transactions = transactions;
        this.actors = actors;
        this.mapper = mapper;
    }

    public record Change(UUID id) {}

    public Change change(Authentication auth, String key, UUID branch, JsonNode body) {
        String payload = body.toString();
        return writes.changeTeachingWork(auth, key, branch, "homework", body.required("action").asText(),
            body.has("id") ? UUID.fromString(body.required("id").asText()) : null, payload, Change.class, (tenant, member) -> new Change(jdbc.queryForObject(
                "SELECT academic.change_homework(?,?,?::jsonb)", UUID.class, member, branch, payload)),
            Change::id);
    }

    public JsonNode plan(Authentication auth, UUID branch, java.time.LocalDate monthStart, UUID selected) {
        var actor = actors.resolve(auth);
        try {
            java.util.function.Supplier<JsonNode> query = () -> jdbc.queryForObject(
                "SELECT academic.homework_board(?,?,?,?,?)::text",
                (rs, n) -> {
                    try {
                        return mapper.readTree(rs.getString(1));
                    } catch (java.io.IOException error) {
                        throw new IllegalStateException("Invalid homework response", error);
                    }
                }, actor.issuer(), actor.subject(), branch, monthStart, selected);
            var tenant = actors.tenantId(auth);
            return transactions.executeAuthorizedRead(tenant, query);
        } catch (RuntimeException error) {
            for (Throwable cause = error; cause != null; cause = cause.getCause()) {
                if (cause instanceof SQLException sql) {
                    if ("23503".equals(sql.getSQLState())) {
                        throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Branch or assignment unavailable.");
                    }
                    if ("42501".equals(sql.getSQLState())) {
                        throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Homework permission required.");
                    }
                }
            }
            throw error;
        }
    }
}
