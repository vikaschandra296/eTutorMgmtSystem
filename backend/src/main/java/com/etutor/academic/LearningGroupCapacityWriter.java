package com.etutor.academic;

import com.etutor.academic.LearningGroupCapacityReader.Capacity;
import java.util.Optional;
import java.util.UUID;
import org.springframework.context.annotation.Profile;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionSynchronizationManager;

/** Persistence for a capacity change after the caller has verified membership and branch access. */
@Repository
@Profile("runtime-db")
public class LearningGroupCapacityWriter {
    private final JdbcTemplate jdbc;

    public LearningGroupCapacityWriter(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    public Optional<Capacity> compareAndSet(UUID tenantId, UUID groupId, int expectedCapacity,
            long expectedRevision, int capacity) {
        if (!TransactionSynchronizationManager.isActualTransactionActive()
                || !Integer.valueOf(TransactionDefinition.ISOLATION_REPEATABLE_READ)
                    .equals(TransactionSynchronizationManager.getCurrentTransactionIsolationLevel())) {
            throw new IllegalStateException("Capacity updates require a repeatable-read transaction");
        }
        if (expectedCapacity < 1 || expectedRevision < 0 || capacity < 1) {
            throw new IllegalArgumentException("Invalid capacity update");
        }

        // V042 writes the same guard row for capacity and occupancy changes. Under
        // repeatable read, a concurrent change to that row fails serialization.
        int changed = jdbc.update("""
            UPDATE academic.learning_group g SET capacity = ?
            WHERE g.tenant_id = ? AND g.id = ? AND g.capacity = ?
              AND COALESCE((
                SELECT c.revision FROM academic.capacity_guard c
                WHERE c.tenant_id = g.tenant_id AND c.group_id = g.id
              ), 0) = ?
            """, capacity, tenantId, groupId, expectedCapacity, expectedRevision);
        if (changed == 0) {
            return Optional.empty();
        }

        // The AFTER trigger has run. Read the revision it wrote in this transaction.
        long revision = jdbc.queryForObject("""
            SELECT revision FROM academic.capacity_guard WHERE tenant_id = ? AND group_id = ?
            """, Long.class, tenantId, groupId);
        return Optional.of(new Capacity(groupId, capacity, revision));
    }
}
