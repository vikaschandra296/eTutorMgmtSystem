package com.etutor.notification;

import java.net.URI;
import java.util.UUID;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.transaction.support.TransactionTemplate;

public final class InvitationEmailRelay {
    private static final Logger LOG = LoggerFactory.getLogger(InvitationEmailRelay.class);

    private final JdbcTemplate jdbc;
    private final TransactionTemplate transactions;
    private final InvitationEmailProvider provider;
    private final URI acceptancePage;

    public InvitationEmailRelay(JdbcTemplate jdbc, TransactionTemplate transactions,
            InvitationEmailProvider provider, URI acceptancePage) {
        if (!"https".equalsIgnoreCase(acceptancePage.getScheme()) || acceptancePage.getHost() == null
                || acceptancePage.getUserInfo() != null || acceptancePage.getRawQuery() != null
                || acceptancePage.getRawFragment() != null || acceptancePage.getRawPath().isBlank()
                || "/".equals(acceptancePage.getRawPath())) {
            throw new IllegalArgumentException("Invitation acceptance requires an HTTPS page URL without query or fragment");
        }
        this.jdbc = jdbc;
        this.transactions = transactions;
        this.provider = provider;
        this.acceptancePage = acceptancePage;
    }

    public boolean deliverOne() {
        var claim = transactions.execute(status -> jdbc.query("""
            SELECT tenant_id, event_id, claim_token FROM integration.claim_invitation_email()
            """, rows -> rows.next() ? new Claim(rows.getObject(1, UUID.class),
                rows.getObject(2, UUID.class), rows.getObject(3, UUID.class)) : null));
        if (claim == null) {
            return false;
        }

        String recipient = transactions.execute(status -> jdbc.queryForObject("""
            SELECT integration.invitation_email_recipient(?, ?, ?)
            """, String.class, claim.tenant(), claim.event(), claim.token()));
        // The lease is durable. The network request runs outside a database transaction.
        String outcome = recipient == null ? "SKIPPED" :
            provider.send(claim.tenant(), claim.event(), recipient, acceptanceLink(claim)).name();
        Boolean accepted = transactions.execute(status -> jdbc.queryForObject("""
            SELECT integration.finish_invitation_email(?, ?, ?, ?)
            """, Boolean.class, claim.tenant(), claim.event(), claim.token(), outcome));
        if (!Boolean.TRUE.equals(accepted) || "FAILED".equals(outcome)) {
            LOG.warn("Invitation email delivery needs attention for event {}", claim.event());
        }
        return true;
    }

    private URI acceptanceLink(Claim claim) {
        return URI.create(acceptancePage.toASCIIString() + "?tenantId=" + claim.tenant()
            + "&invitationId=" + claim.event());
    }

    private record Claim(UUID tenant, UUID event, UUID token) {}
}
