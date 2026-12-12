package com.etutor.academic;

import com.etutor.onboarding.OnboardingWrites;
import java.util.List;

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
public class CalendarService {
    private final OnboardingWrites writes;
    private final JdbcTemplate jdbc;
    private final TenantTransactionRunner transactions;
    private final AuthenticatedActorResolver actors;
    private final ObjectMapper mapper;

    public CalendarService(JdbcTemplate jdbc, TenantTransactionRunner transactions,
            AuthenticatedActorResolver actors, ObjectMapper mapper, OnboardingWrites writes) {
        this.writes = writes;
        this.jdbc = jdbc;
        this.transactions = transactions;
        this.actors = actors;
        this.mapper = mapper;
    }

    public record Entry(UUID id, long revision, UUID year, String category, String title,
                        java.time.LocalDate start, java.time.LocalDate end, String description, boolean cancelled) {}

    public record Saved(UUID id, long revision) {}

    public Saved save(Authentication auth, String key, UUID branch, Entry entry) {
        return writes.executeForBranch(auth, key, "academic.calendar.manage", List.of(branch, entry),
            Saved.class, 200, (tenant, member) -> jdbc.queryForObject(
                "SELECT id,revision FROM academic.save_calendar_entry(?,?,?,?,?,?,?,?,?,?,?)",
                (rows, row) -> new Saved(rows.getObject("id", UUID.class), rows.getLong("revision")),
                member, branch, entry.id(), entry.revision(), entry.year(), entry.category(), entry.title(),
                entry.start(), entry.end(), entry.description(), entry.cancelled()), Saved::id, branch);
    }

    public JsonNode plan(Authentication auth, UUID branch, java.time.LocalDate monthStart) {
        var actor = actors.resolve(auth);
        try {
            java.util.function.Supplier<JsonNode> query = () -> jdbc.queryForObject(
                "SELECT academic.calendar_month(?,?,?,?)::text",
                (rs, n) -> {
                    try {
                        return mapper.readTree(rs.getString(1));
                    } catch (java.io.IOException error) {
                        throw new IllegalStateException("Invalid calendar response", error);
                    }
                }, actor.issuer(), actor.subject(), branch, monthStart);
            var tenant = actors.tenantId(auth);
            return transactions.executeAuthorizedRead(tenant, query);
        } catch (RuntimeException error) {
            for (Throwable cause = error; cause != null; cause = cause.getCause()) {
                if (cause instanceof SQLException sql) {
                    if ("23503".equals(sql.getSQLState())) {
                        throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Branch unavailable.");
                    }
                    if ("42501".equals(sql.getSQLState())) {
                        throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Calendar permission required.");
                    }
                }
            }
            throw error;
        }
    }
}
