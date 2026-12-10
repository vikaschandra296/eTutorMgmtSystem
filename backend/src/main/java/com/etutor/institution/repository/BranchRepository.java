package com.etutor.institution.repository;

import com.etutor.institution.domain.Branch;
import java.util.Optional;
import java.util.UUID;

public interface BranchRepository {
    Optional<Branch> findById(UUID tenantId, UUID branchId);
    Branch insert(Branch branch);
}
