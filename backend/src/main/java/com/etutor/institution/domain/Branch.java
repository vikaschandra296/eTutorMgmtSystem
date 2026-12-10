package com.etutor.institution.domain;

import java.util.Objects;
import java.util.UUID;

public record Branch(UUID tenantId, UUID id, String code, String name, Status status, long version) {
    public enum Status { ACTIVE, CLOSING, INACTIVE }

    public Branch {
        Objects.requireNonNull(tenantId);
        Objects.requireNonNull(id);
        Objects.requireNonNull(status);
        if (code == null || code.isBlank() || code.codePointCount(0, code.length()) > 40
                || name == null || name.isBlank() || name.codePointCount(0, name.length()) > 200
                || version < 0) {
            throw new IllegalArgumentException("Invalid branch state");
        }
    }
}
