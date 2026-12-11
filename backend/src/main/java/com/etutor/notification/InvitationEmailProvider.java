package com.etutor.notification;

import java.net.URI;
import java.util.UUID;

@FunctionalInterface
public interface InvitationEmailProvider {
    Outcome send(UUID tenant, UUID event, String recipient, URI acceptanceLink);

    enum Outcome { SENT, RETRY, FAILED }
}
