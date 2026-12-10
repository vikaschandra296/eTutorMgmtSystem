package com.etutor.academic;

import com.etutor.academic.LearningGroupCapacityReader.Capacity;
import com.etutor.shared.persistence.TenantTransactionRunner;
import com.etutor.shared.security.AuthenticatedActor;
import java.nio.ByteBuffer;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.sql.SQLException;
import java.util.UUID;
import org.springframework.context.annotation.Profile;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

@Service
@Profile("runtime-db")
public class LearningGroupCapacityService {
    private static final String OPERATION = "ACADEMIC_CAPACITY_UPDATE";
    private static final int MAX_ATTEMPTS = 3;

    private final TenantTransactionRunner transactions;
    private final LearningGroupCapacityReader reader;
    private final LearningGroupCapacityWriter writer;
    private final JdbcTemplate jdbc;

    public LearningGroupCapacityService(TenantTransactionRunner transactions, LearningGroupCapacityReader reader,
            LearningGroupCapacityWriter writer, JdbcTemplate jdbc) {
        this.transactions = transactions;
        this.reader = reader;
        this.writer = writer;
        this.jdbc = jdbc;
    }

    public Capacity update(UUID tenant, AuthenticatedActor actor, UUID group, String key,
            int expectedCapacity, long expectedRevision, int capacity) {
        var hash = requestHash(group, expectedCapacity, expectedRevision, capacity);
        for (int attempt = 1; attempt <= MAX_ATTEMPTS; attempt++) {
            try {
                return transactions.executeAuthorizedWrite(tenant, () -> {
                    var authorized = reader.authorizedCapacity(tenant, actor, group);
                    UUID member = authorized.membershipId();
                    int claimed = jdbc.update("""
                        INSERT INTO integration.idempotency_request
                            (tenant_id, actor_id, operation, idempotency_key, request_hash)
                        VALUES (?, ?, ?, ?, ?)
                        ON CONFLICT (tenant_id, actor_id, operation, idempotency_key) DO NOTHING
                        """, tenant, member, OPERATION, key, hash);
                    if (claimed == 0) {
                        return replay(tenant, member, key, hash);
                    }
                    Capacity result = writer.compareAndSet(tenant, group, expectedCapacity, expectedRevision, capacity)
                        .orElseThrow(() -> conflict("Capacity or revision has changed."));
                    int completed = jdbc.update("""
                        UPDATE integration.idempotency_request
                        SET status = 'COMPLETED', response_status = 200, completed_at = clock_timestamp(),
                            resource_id = ?, response_body = jsonb_build_object(
                                'id', CAST(? AS uuid), 'capacity', CAST(? AS integer), 'revision', CAST(? AS bigint))
                        WHERE tenant_id = ? AND actor_id = ? AND operation = ? AND idempotency_key = ?
                          AND status = 'IN_PROGRESS'
                        """, result.id(), result.id(), result.capacity(), result.revision(),
                        tenant, member, OPERATION, key);
                    if (completed != 1) {
                        throw new IllegalStateException("Capacity replay record could not be completed");
                    }
                    return result;
                });
            } catch (RuntimeException failure) {
                switch (sqlState(failure)) {
                    case "40001", "40P01" -> {
                        if (attempt == MAX_ATTEMPTS) {
                            throw conflict("Capacity is changing concurrently. Retry the request.");
                        }
                    }
                    case "23514" -> {
                        if (sqlException(failure).getMessage().contains("Learning group capacity exceeded")) {
                            throw conflict("Capacity cannot be lower than current occupancy.");
                        }
                        throw failure;
                    }
                    default -> throw failure;
                }
            }
        }
        throw new IllegalStateException("Capacity update retry limit was not enforced");
    }

    private Capacity replay(UUID tenant, UUID member, String key, byte[] hash) {
        return jdbc.query("""
            SELECT response_body->>'id' AS id, (response_body->>'capacity')::integer AS capacity,
                   (response_body->>'revision')::bigint AS revision
            FROM integration.idempotency_request
            WHERE tenant_id = ? AND actor_id = ? AND operation = ? AND idempotency_key = ?
              AND request_hash = ? AND status = 'COMPLETED' AND response_body IS NOT NULL
            """, rows -> {
                if (!rows.next()) {
                    throw conflict("Idempotency key is already in use.");
                }
                return new Capacity(UUID.fromString(rows.getString("id")), rows.getInt("capacity"), rows.getLong("revision"));
            }, tenant, member, OPERATION, key, hash);
    }

    private static byte[] requestHash(UUID group, int expectedCapacity, long expectedRevision, int capacity) {
        var payload = ByteBuffer.allocate(4 * Long.BYTES)
            .putLong(group.getMostSignificantBits()).putLong(group.getLeastSignificantBits())
            .putInt(expectedCapacity).putLong(expectedRevision).putInt(capacity);
        try {
            return MessageDigest.getInstance("SHA-256").digest(payload.array());
        } catch (NoSuchAlgorithmException failure) {
            throw new IllegalStateException(failure);
        }
    }

    private static SQLException sqlException(Throwable failure) {
        for (Throwable cause = failure; cause != null; cause = cause.getCause()) {
            if (cause instanceof SQLException sql) {
                return sql;
            }
        }
        return null;
    }

    private static String sqlState(Throwable failure) {
        var sql = sqlException(failure);
        return sql == null || sql.getSQLState() == null ? "" : sql.getSQLState();
    }

    private static ResponseStatusException conflict(String detail) {
        return new ResponseStatusException(HttpStatus.CONFLICT, detail);
    }
}
