package com.etutor;

import com.etutor.notification.InvitationEmailProvider.Outcome;
import com.etutor.notification.InvitationEmailRelay;
import java.net.URI;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.datasource.DataSourceTransactionManager;
import org.springframework.jdbc.datasource.DriverManagerDataSource;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionSynchronizationManager;
import org.springframework.transaction.support.TransactionTemplate;

import static org.junit.jupiter.api.Assertions.*;

final class InvitationEmailRelayProbe {
    static void verify(String url, String user, String password, String role, UUID tenant,
            JdbcTemplate runtime, PlatformTransactionManager manager) {
        var source = new DriverManagerDataSource(url, user, password);
        var admin = new JdbcTemplate(source);
        admin.execute("""
            GRANT EXECUTE ON FUNCTION integration.claim_invitation_email(),
                integration.invitation_email_recipient(uuid,uuid,uuid),
                integration.finish_invitation_email(uuid,uuid,uuid,text) TO
            """ + role);

        UUID inviter = admin.queryForObject(
            "SELECT id FROM iam.membership WHERE tenant_id=? AND subject='capacity-probe'", UUID.class, tenant);
        UUID created = seed(admin, source, tenant, inviter, "relay@example.invalid");
        UUID stale = seed(admin, source, tenant, inviter, "stale@example.invalid");
        UUID rejected = seed(admin, source, tenant, inviter, "rejected@example.invalid");
        UUID unrelated = UUID.randomUUID();
        admin.update("UPDATE iam.admin_invitation SET status='REVOKED' WHERE tenant_id=? AND id=?", tenant, stale);
        admin.update("""
            INSERT INTO integration.outbox(tenant_id,event_id,aggregate_id,aggregate_version,event_type,schema_version,payload)
            VALUES (?,?,?,1,'OtherEvent',1,'{}')
            """, tenant, unrelated, unrelated);
        var seen = new ArrayList<UUID>();
        var relay = new InvitationEmailRelay(runtime, new TransactionTemplate(manager), (scope, event, email, link) -> {
            assertFalse(TransactionSynchronizationManager.isActualTransactionActive(), "Network calls must release DB transactions");
            assertEquals(tenant, scope);
            assertEquals("https://school.example.invalid/accept?tenantId=" + tenant + "&invitationId=" + event, link.toString());
            seen.add(event);
            if (event.equals(rejected)) {
                assertEquals("rejected@example.invalid", email);
                return Outcome.FAILED;
            }
            assertEquals(created, event, "Ineligible invitations must never reach the provider");
            assertEquals("relay@example.invalid", email);
            return seen.indexOf(created) == seen.lastIndexOf(created) ? Outcome.RETRY : Outcome.SENT;
        }, URI.create("https://school.example.invalid/accept"));

        drain(relay);
        assertEquals(List.of(created, rejected), seen);
        assertEquals("SKIPPED", state(admin, tenant, stale));
        assertEquals("FAILED", state(admin, tenant, rejected));
        assertNull(state(admin, tenant, created));
        assertNull(state(admin, tenant, unrelated));
        assertEquals(0, admin.queryForObject("""
            SELECT invitation_delivery_attempts FROM integration.outbox WHERE tenant_id=? AND event_id=?
            """, Integer.class, tenant, unrelated));

        admin.update("""
            UPDATE integration.outbox SET invitation_next_attempt_at=clock_timestamp()-interval '1 second'
            WHERE tenant_id=? AND event_id=?
            """, tenant, created);
        assertTrue(relay.deliverOne());
        assertFalse(relay.deliverOne());
        assertEquals(List.of(created, rejected, created), seen);
        assertEquals("SENT", state(admin, tenant, created));
        assertEquals(2, admin.queryForObject("""
            SELECT invitation_delivery_attempts FROM integration.outbox WHERE tenant_id=? AND event_id=?
            """, Integer.class, tenant, created));

        UUID abandoned = seed(admin, source, tenant, inviter, "abandoned@example.invalid");
        var transaction = new TransactionTemplate(manager);
        UUID oldToken = transaction.execute(status -> runtime.queryForObject(
            "SELECT claim_token FROM integration.claim_invitation_email()", UUID.class));
        assertNotNull(oldToken);
        admin.update("""
            UPDATE integration.outbox SET invitation_next_attempt_at=clock_timestamp()-interval '1 second'
            WHERE tenant_id=? AND event_id=?
            """, tenant, abandoned);
        assertEquals(false, transaction.execute(status -> runtime.queryForObject(
            "SELECT integration.finish_invitation_email(?,?,?,'SKIPPED')", Boolean.class, tenant, abandoned, oldToken)));
        UUID newToken = transaction.execute(status -> runtime.queryForObject(
            "SELECT claim_token FROM integration.claim_invitation_email()", UUID.class));
        assertNotNull(newToken);
        assertNotEquals(oldToken, newToken);
        transaction.executeWithoutResult(status -> {
            assertNull(runtime.queryForObject("SELECT integration.invitation_email_recipient(?,?,?)",
                String.class, tenant, abandoned, oldToken));
            assertEquals("abandoned@example.invalid", runtime.queryForObject(
                "SELECT integration.invitation_email_recipient(?,?,?)", String.class, tenant, abandoned, newToken));
            assertEquals(false, runtime.queryForObject("SELECT integration.finish_invitation_email(?,?,?,'SENT')",
                Boolean.class, tenant, abandoned, oldToken));
            assertEquals(true, runtime.queryForObject("SELECT integration.finish_invitation_email(?,?,?,'SENT')",
                Boolean.class, tenant, abandoned, newToken));
        });

        UUID pastRetryHorizon = seed(admin, source, tenant, inviter, "delayed@example.invalid");
        admin.update("""
            UPDATE integration.outbox SET invitation_delivery_attempts=1,
                invitation_first_attempt_at=clock_timestamp()-interval '13 hours',
                invitation_next_attempt_at=clock_timestamp()-interval '1 hour'
            WHERE tenant_id=? AND event_id=?
            """, tenant, pastRetryHorizon);
        assertFalse(relay.deliverOne());
        assertEquals("FAILED", state(admin, tenant, pastRetryHorizon));
    }

    private static void drain(InvitationEmailRelay relay) {
        for (int i = 0; i < 20; i++) {
            if (!relay.deliverOne()) {
                return;
            }
        }
        fail("Invitation relay did not drain the synthetic queue");
    }

    private static String state(JdbcTemplate admin, UUID tenant, UUID invitation) {
        return admin.queryForObject("""
            SELECT invitation_delivery_state FROM integration.outbox WHERE tenant_id=? AND event_id=?
            """, String.class, tenant, invitation);
    }

    private static UUID seed(JdbcTemplate admin, DriverManagerDataSource source, UUID tenant, UUID member, String email) {
        UUID id = UUID.randomUUID();
        new TransactionTemplate(new DataSourceTransactionManager(source)).executeWithoutResult(status -> {
            admin.queryForObject("SELECT set_config('app.tenant_id', ?, true)", String.class, tenant.toString());
            admin.update("INSERT INTO iam.admin_invitation(tenant_id,id,invited_by,email) VALUES (?,?,?,?)",
                tenant, id, member, email);
        });
        return id;
    }
}
