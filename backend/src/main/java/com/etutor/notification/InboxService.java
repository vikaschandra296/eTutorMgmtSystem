package com.etutor.notification;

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
public class InboxService {
    private final JdbcTemplate jdbc;
    private final TenantTransactionRunner transactions;
    private final AuthenticatedActorResolver actors;
    private final ObjectMapper mapper;

    public InboxService(JdbcTemplate jdbc, TenantTransactionRunner transactions,
            AuthenticatedActorResolver actors, ObjectMapper mapper) {
        this.jdbc = jdbc;
        this.transactions = transactions;
        this.actors = actors;
        this.mapper = mapper;
    }

    public JsonNode inbox(Authentication auth, UUID branch, String category, String action, String key, int offset) {
        var actor = actors.resolve(auth);
        try {
            java.util.function.Supplier<JsonNode> query = () -> jdbc.queryForObject(
                "SELECT integration.staff_inbox(?,?,?,?,?,?,?)::text",
                (rs, n) -> {
                    try {
                        return mapper.readTree(rs.getString(1));
                    } catch (java.io.IOException error) {
                        throw new IllegalStateException("Invalid inbox response", error);
                    }
                }, actor.issuer(), actor.subject(), branch, category, action, key, offset);
            var tenant = actors.tenantId(auth);
            return action.equals("LIST") ? transactions.executeAuthorizedRead(tenant, query)
                : transactions.executeAuthorizedWrite(tenant, query);
        } catch (RuntimeException error) {
            for (Throwable cause = error; cause != null; cause = cause.getCause()) {
                if (cause instanceof SQLException sql) {
                    if ("23503".equals(sql.getSQLState())) {
                        throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Branch or notification unavailable.");
                    }
                    if ("42501".equals(sql.getSQLState())) {
                        throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Active membership required.");
                    }
                }
            }
            throw error;
        }
    }
}
