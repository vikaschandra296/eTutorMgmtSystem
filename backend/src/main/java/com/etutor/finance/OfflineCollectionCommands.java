package com.etutor.finance;

import com.etutor.onboarding.OnboardingWrites;
import java.math.BigDecimal;
import java.sql.SQLException;
import java.time.LocalDate;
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
public class OfflineCollectionCommands {
    private final OnboardingWrites writes;
    private final JdbcTemplate jdbc;

    public OfflineCollectionCommands(OnboardingWrites writes, JdbcTemplate jdbc) {
        this.writes = writes;
        this.jdbc = jdbc;
    }

    public PendingCollection record(Authentication actor, String key, UUID branch, UUID feeAccount,
            String reference, BigDecimal amount) {
        var canonicalAmount = amount.setScale(4);
        return writes.executeForBranch(actor, key, "finance.offline_collection.record",
            List.of(branch, feeAccount, reference, canonicalAmount), PendingCollection.class, 202, (tenant, membership) -> {
                try {
                    return jdbc.queryForObject("SELECT * FROM finance.record_offline_cash(?, ?, ?, ?, ?)",
                        (rows, row) -> new PendingCollection(rows.getObject("payment_id", UUID.class),
                            feeAccount, canonicalAmount.toPlainString(), rows.getString("currency"), "PENDING"),
                        feeAccount, branch, membership, reference, canonicalAmount);
                } catch (RuntimeException failure) {
                    for (Throwable cause = failure; cause != null; cause = cause.getCause()) {
                        if (cause instanceof SQLException sql && "P0002".equals(sql.getSQLState())) {
                            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Fee account unavailable.");
                        }
                    }
                    throw failure;
                }
            }, PendingCollection::paymentId, branch);
    }

    public ApprovedCollection approve(Authentication actor, String key, UUID branch, UUID payment,
            LocalDate effectiveOn) {
        return writes.executeForBranch(actor, key, "finance.offline_collection.approve",
            List.of(branch, payment, effectiveOn), ApprovedCollection.class, 200, (tenant, membership) -> {
                try {
                    return jdbc.queryForObject("SELECT * FROM finance.approve_offline_cash(?, ?, ?, ?)",
                        (rows, row) -> new ApprovedCollection(payment, rows.getObject("journal_id", UUID.class),
                            rows.getObject("receipt_id", UUID.class), rows.getString("receipt_number"),
                            rows.getBigDecimal("amount").toPlainString(), rows.getString("currency"), "SETTLED"),
                        payment, branch, membership, effectiveOn);
                } catch (RuntimeException failure) {
                    for (Throwable cause = failure; cause != null; cause = cause.getCause()) {
                        if (cause instanceof SQLException sql && sql.getSQLState() != null) {
                            throw switch (sql.getSQLState()) {
                                case "P0002" -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Offline collection unavailable.");
                                case "P1001" -> new ResponseStatusException(HttpStatus.FORBIDDEN, "Independent approval is required.");
                                case "23514" -> new ResponseStatusException(HttpStatus.CONFLICT, "Offline collection cannot be posted.");
                                default -> failure;
                            };
                        }
                    }
                    throw failure;
                }
            }, ApprovedCollection::paymentId, branch);
    }

    public PendingAllocation requestAllocation(Authentication actor, String key, UUID branch, UUID payment,
            UUID demand, BigDecimal amount, LocalDate effectiveOn) {
        return writes.executeForBranch(actor, key, "finance.offline_collection.allocate",
            List.of(branch, payment, demand, amount, effectiveOn), PendingAllocation.class, 202, (tenant, membership) -> {
                try {
                    return jdbc.queryForObject("SELECT * FROM finance.request_offline_cash_allocation(?, ?, ?, ?, ?, ?)",
                        (rows, row) -> new PendingAllocation(rows.getObject("request_id", UUID.class), payment, demand,
                            amount.toPlainString(), rows.getString("currency"), "PENDING"),
                        payment, branch, demand, membership, amount, effectiveOn);
                } catch (RuntimeException failure) {
                    throw allocationFailure(failure);
                }
            }, PendingAllocation::requestId, branch);
    }

    public PostedAllocation approveAllocation(Authentication actor, String key, UUID branch, UUID request) {
        return writes.executeForBranch(actor, key, "finance.offline_collection.approve_allocation",
            List.of(branch, request), PostedAllocation.class, 200, (tenant, membership) -> {
                try {
                    return jdbc.queryForObject("SELECT * FROM finance.approve_offline_cash_allocation(?, ?, ?)",
                        (rows, row) -> new PostedAllocation(request, rows.getObject("payment_id", UUID.class),
                            rows.getObject("demand_id", UUID.class), rows.getObject("journal_id", UUID.class),
                            rows.getBigDecimal("amount").toPlainString(), rows.getString("currency"), "POSTED"),
                        request, branch, membership);
                } catch (RuntimeException failure) {
                    throw allocationFailure(failure);
                }
            }, PostedAllocation::requestId, branch);
    }

    private static RuntimeException allocationFailure(RuntimeException failure) {
        for (Throwable cause = failure; cause != null; cause = cause.getCause()) {
            if (cause instanceof SQLException sql && sql.getSQLState() != null) {
                return switch (sql.getSQLState()) {
                    case "P0002" -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Payment, demand, or allocation unavailable.");
                    case "P1001" -> new ResponseStatusException(HttpStatus.FORBIDDEN, "Independent allocation approval is required.");
                    case "23505", "23514" -> new ResponseStatusException(HttpStatus.CONFLICT, "Allocation cannot be posted.");
                    default -> failure;
                };
            }
        }
        return failure;
    }

    public record PendingAllocation(UUID requestId, UUID paymentId, UUID demandId, String amount, String currency,
                                    String status) {}

    public record PostedAllocation(UUID requestId, UUID paymentId, UUID demandId, UUID journalId, String amount,
                                   String currency, String status) {}

    public record ApprovedCollection(UUID paymentId, UUID journalId, UUID receiptId, String receiptNumber,
                                     String amount, String currency, String status) {}

    public record PendingCollection(UUID paymentId, UUID feeAccountId, String amount, String currency, String status) {}
}
