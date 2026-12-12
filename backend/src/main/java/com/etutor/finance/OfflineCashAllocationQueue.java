package com.etutor.finance;

import com.etutor.shared.persistence.TenantTransactionRunner;
import com.etutor.shared.security.AuthenticatedActorResolver;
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
public class OfflineCashAllocationQueue {
    private final TenantTransactionRunner transactions;
    private final AuthenticatedActorResolver actors;
    private final JdbcTemplate jdbc;

    public OfflineCashAllocationQueue(TenantTransactionRunner transactions, AuthenticatedActorResolver actors, JdbcTemplate jdbc) {
        this.transactions = transactions;
        this.actors = actors;
        this.jdbc = jdbc;
    }

    public String statement(Authentication authentication, UUID branch, UUID account, UUID afterPayment) {
        var actor = actors.resolve(authentication);
        var tenant = actors.tenantId(authentication);
        try {
            return transactions.executeAuthorizedRead(tenant, () -> jdbc.queryForObject(
                "SELECT finance.fee_statement(?, ?, ?, ?, ?)::text", String.class,
                actor.issuer(), actor.subject(), branch, account, afterPayment));
        } catch (RuntimeException failure) {
            throw translate(failure);
        }
    }

    public Page read(Authentication authentication, UUID branch, int limit, Cursor after) {
        var actor = actors.resolve(authentication);
        var tenant = actors.tenantId(authentication);
        try {
            List<Item> rows = transactions.executeAuthorizedRead(tenant, () -> jdbc.query("""
                SELECT * FROM finance.pending_offline_cash_allocations(?, ?, ?, ?, ?, ?)
                ORDER BY requested_at, request_id
                """, (rs, row) -> new Item(rs.getObject("request_id", UUID.class), rs.getObject("payment_id", UUID.class),
                    rs.getObject("demand_id", UUID.class), rs.getBigDecimal("amount").toPlainString(),
                    rs.getString("currency"), rs.getObject("effective_on", LocalDate.class),
                    rs.getObject("requested_at", OffsetDateTime.class)),
                actor.issuer(), actor.subject(), branch, after == null ? null : after.requestedAt(),
                after == null ? null : after.requestId(), limit + 1));
            if (rows.size() <= limit) {
                return new Page(rows, null);
            }
            Item last = rows.get(limit - 1);
            return new Page(List.copyOf(rows.subList(0, limit)), new Cursor(last.requestedAt(), last.requestId()));
        } catch (RuntimeException failure) {
            throw translate(failure);
        }
    }

    private static RuntimeException translate(RuntimeException failure) {
        for (Throwable cause = failure; cause != null; cause = cause.getCause()) {
            if (cause instanceof SQLException sql && sql.getSQLState() != null) {
                return switch (sql.getSQLState()) {
                    case "42501" -> new ResponseStatusException(HttpStatus.FORBIDDEN, "Allocation approval permission required.");
                    case "P0002" -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Requested record unavailable.");
                    default -> failure;
                };
            }
        }
        return failure;
    }

    public record Item(UUID requestId, UUID paymentId, UUID demandId, String amount, String currency,
                       LocalDate effectiveOn, OffsetDateTime requestedAt) {}

    public record Cursor(OffsetDateTime requestedAt, UUID requestId) {}

    public record Page(List<Item> items, Cursor nextCursor) {}
}
