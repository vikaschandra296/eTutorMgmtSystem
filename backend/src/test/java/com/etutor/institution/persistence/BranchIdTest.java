package com.etutor.institution.persistence;

import java.util.UUID;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class BranchIdTest {
    @Test
    void identityIncludesTenantAndBranch() {
        UUID tenant = UUID.randomUUID();
        UUID branch = UUID.randomUUID();
        var key = new BranchId(tenant, branch);
        var same = new BranchId(tenant, branch);
        assertEquals(key, same);
        assertEquals(key.hashCode(), same.hashCode());
        assertNotEquals(key, new BranchId(UUID.randomUUID(), branch));
        assertNotEquals(key, new BranchId(tenant, UUID.randomUUID()));
    }

    @Test
    void rejectsMissingIdentityComponents() {
        assertThrows(NullPointerException.class, () -> new BranchId(null, UUID.randomUUID()));
        assertThrows(NullPointerException.class, () -> new BranchId(UUID.randomUUID(), null));
    }
}
