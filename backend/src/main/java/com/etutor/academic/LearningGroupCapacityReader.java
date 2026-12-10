package com.etutor.academic;

import com.etutor.shared.persistence.TenantTransactionRunner;
import com.etutor.shared.security.AuthenticatedActor;
import java.util.UUID;
import org.springframework.context.annotation.Profile;
import org.springframework.http.HttpStatus;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

@Service
@Profile("runtime-db")
public class LearningGroupCapacityReader {
    private static final String READ_CAPACITY = """
        WITH authorized_member AS (
            SELECT m.tenant_id, m.id
            FROM iam.membership m
            WHERE m.tenant_id = ? AND m.issuer = ? AND m.subject = ? AND m.status = 'ACTIVE'
              AND EXISTS (
                SELECT 1
                FROM iam.membership_role mr
                JOIN iam.role_permission rp
                  ON rp.tenant_id = mr.tenant_id AND rp.role_id = mr.role_id
                WHERE mr.tenant_id = m.tenant_id AND mr.membership_id = m.id
                  AND rp.permission_code = 'academic.capacity.manage'
              )
        )
        SELECT m.id AS membership_id, g.id, g.capacity, COALESCE(c.revision, 0) AS revision
        FROM authorized_member m
        LEFT JOIN academic.learning_group g
          ON g.tenant_id = m.tenant_id AND g.id = ?
          AND EXISTS (
            SELECT 1 FROM iam.branch_grant b
            WHERE b.tenant_id = m.tenant_id AND b.membership_id = m.id AND b.branch_id = g.branch_id
          )
        LEFT JOIN academic.capacity_guard c ON c.tenant_id = g.tenant_id AND c.group_id = g.id
        """;

    private final TenantTransactionRunner transactions;
    private final JdbcTemplate jdbc;

    public LearningGroupCapacityReader(TenantTransactionRunner transactions, JdbcTemplate jdbc) {
        this.transactions = transactions;
        this.jdbc = jdbc;
    }

    public Capacity read(UUID tenantId, AuthenticatedActor actor, UUID groupId) {
        return transactions.executeAuthorizedRead(tenantId, () -> authorizedCapacity(tenantId, actor, groupId).capacity());
    }

    AuthorizedCapacity authorizedCapacity(UUID tenantId, AuthenticatedActor actor, UUID groupId) {
        return jdbc.query(READ_CAPACITY, rows -> {
            if (!rows.next()) {
                throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Capacity access denied.");
            }
            UUID id = rows.getObject("id", UUID.class);
            if (id == null) {
                throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Learning group unavailable.");
            }
            return new AuthorizedCapacity(rows.getObject("membership_id", UUID.class),
                new Capacity(id, rows.getInt("capacity"), rows.getLong("revision")));
        }, tenantId, actor.issuer(), actor.subject(), groupId);
    }

    record AuthorizedCapacity(UUID membershipId, Capacity capacity) {}

    public record Capacity(UUID id, int capacity, long revision) {}
}
