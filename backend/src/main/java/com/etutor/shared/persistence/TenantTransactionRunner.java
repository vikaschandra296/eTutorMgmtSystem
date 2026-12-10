package com.etutor.shared.persistence;

import com.etutor.shared.security.VerifiedTenantContext;
import java.util.Objects;
import java.util.UUID;
import java.util.function.Supplier;
import org.springframework.context.annotation.Profile;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Component;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.transaction.support.TransactionTemplate;

/**
 * Executes tenant-scoped operations with one Spring-managed JPA/JDBC transaction.
 * Callers must first verify active membership and authorization in the identity service;
 * VerifiedTenantContext is a transport value, not an authorization token.
 */
@Component
@Profile("runtime-db")
public final class TenantTransactionRunner {
    private final TransactionTemplate transactions;
    private final TransactionTemplate repeatableRead;
    private final JdbcTemplate jdbc;

    public TenantTransactionRunner(PlatformTransactionManager manager, JdbcTemplate jdbc) {
        this.transactions = new TransactionTemplate(Objects.requireNonNull(manager));
        this.repeatableRead = new TransactionTemplate(manager);
        this.repeatableRead.setIsolationLevel(TransactionDefinition.ISOLATION_REPEATABLE_READ);
        this.jdbc = Objects.requireNonNull(jdbc);
    }

    public <T> T execute(VerifiedTenantContext context, Supplier<T> operation) {
        return executeScoped(transactions, context.tenantId(), operation);
    }

    /** Reads must verify membership and resource authorization inside the scoped query. */
    public <T> T executeAuthorizedRead(UUID candidateTenantId, Supplier<T> query) {
        return executeScoped(transactions, candidateTenantId, query);
    }

    /** The command must authorize the actor and resource in this transaction before any mutation. */
    public <T> T executeAuthorizedWrite(UUID candidateTenantId, Supplier<T> command) {
        return executeScoped(repeatableRead, candidateTenantId, command);
    }

    private <T> T executeScoped(TransactionTemplate template, UUID tenantId, Supplier<T> operation) {
        Objects.requireNonNull(tenantId);
        Objects.requireNonNull(operation);
        if (TransactionSynchronizationManager.isActualTransactionActive()) {
            throw new IllegalStateException("Nested tenant transactions are not allowed");
        }
        return template.execute(status -> {
            var value = jdbc.queryForObject("SELECT set_config('app.tenant_id', ?, true)",
                String.class, tenantId.toString());
            if (!tenantId.toString().equals(value)) {
                throw new IllegalStateException("Tenant context binding failed");
            }
            return operation.get();
        });
    }
}
