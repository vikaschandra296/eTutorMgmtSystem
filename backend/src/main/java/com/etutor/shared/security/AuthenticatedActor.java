package com.etutor.shared.security;

import java.util.Objects;

public record AuthenticatedActor(String issuer, String subject) {
    public AuthenticatedActor {
        Objects.requireNonNull(issuer);
        Objects.requireNonNull(subject);
        if (issuer.isBlank() || subject.isBlank()) {
            throw new IllegalArgumentException("Actor identity is incomplete");
        }
    }
}
