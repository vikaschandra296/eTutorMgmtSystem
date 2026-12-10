package com.etutor.institution.persistence;

import jakarta.persistence.Column;
import jakarta.persistence.Embeddable;
import java.io.Serializable;
import java.util.Objects;
import java.util.UUID;

@Embeddable
public class BranchId implements Serializable {
    @Column(name = "tenant_id", nullable = false, updatable = false)
    private UUID tenantId;
    @Column(name = "id", nullable = false, updatable = false)
    private UUID id;

    protected BranchId() {}
    public BranchId(UUID tenantId, UUID id) {
        this.tenantId = Objects.requireNonNull(tenantId);
        this.id = Objects.requireNonNull(id);
    }
    public UUID tenantId() { return tenantId; }
    public UUID id() { return id; }
    @Override public boolean equals(Object other) {
        return other instanceof BranchId that
            && Objects.equals(tenantId, that.tenantId)
            && Objects.equals(id, that.id);
    }
    @Override public int hashCode() { return Objects.hash(tenantId, id); }
}
