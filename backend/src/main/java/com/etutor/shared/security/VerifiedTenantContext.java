package com.etutor.shared.security;

import java.util.Objects;
import java.util.UUID;

// Created by the membership authorization service only after database verification.
// This value object is not itself proof of authorization.
public record VerifiedTenantContext(UUID tenantId, UUID membershipId, AuthenticatedActor actor) {
    public VerifiedTenantContext {
        Objects.requireNonNull(tenantId);
        Objects.requireNonNull(membershipId);
        Objects.requireNonNull(actor);
    }
}
