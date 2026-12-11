package com.etutor.finance;

import com.etutor.onboarding.OnboardingWrites;
import java.math.BigDecimal;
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

    public record PendingCollection(UUID paymentId, UUID feeAccountId, String amount, String currency, String status) {}
}
