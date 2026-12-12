package com.etutor.academic;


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
public class TeacherWorkspaceService {
    private final JdbcTemplate jdbc;
    private final TenantTransactionRunner transactions;
    private final AuthenticatedActorResolver actors;
    private final ObjectMapper mapper;

    public TeacherWorkspaceService(JdbcTemplate jdbc, TenantTransactionRunner transactions,
            AuthenticatedActorResolver actors, ObjectMapper mapper) {
        this.jdbc = jdbc;
        this.transactions = transactions;
        this.actors = actors;
        this.mapper = mapper;
    }

    public JsonNode plan(Authentication auth, UUID branch) {
        var actor = actors.resolve(auth);
        try {
            java.util.function.Supplier<JsonNode> query = () -> jdbc.queryForObject(
                "SELECT academic.teacher_workspace(?,?,?)::text",
                (rs, n) -> {
                    try {
                        return mapper.readTree(rs.getString(1));
                    } catch (java.io.IOException error) {
                        throw new IllegalStateException("Invalid workspace response", error);
                    }
                }, actor.issuer(), actor.subject(), branch);
            var tenant = actors.tenantId(auth);
            return transactions.executeAuthorizedRead(tenant, query);
        } catch (RuntimeException error) {
            for (Throwable cause = error; cause != null; cause = cause.getCause()) {
                if (cause instanceof SQLException sql) {
                    if ("23503".equals(sql.getSQLState())) {
                        throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Branch unavailable.");
                    }
                    if ("42501".equals(sql.getSQLState())) {
                        throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Teacher permission required.");
                    }
                }
            }
            throw error;
        }
    }
}
