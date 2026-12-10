package com.etutor.institution.persistence;

import com.etutor.institution.domain.Branch;
import com.etutor.institution.repository.BranchRepository;
import jakarta.persistence.EntityManager;
import java.util.Objects;
import java.util.Optional;
import java.util.UUID;

/** Wired explicitly only in the verified tenant transaction runtime. */
public final class JpaBranchRepository implements BranchRepository {
    private final EntityManager entityManager;

    public JpaBranchRepository(EntityManager entityManager) {
        this.entityManager = Objects.requireNonNull(entityManager);
    }

    @Override
    public Optional<Branch> findById(UUID tenantId, UUID branchId) {
        return Optional.ofNullable(entityManager.find(BranchEntity.class,
            new BranchId(tenantId, branchId))).map(BranchEntity::toDomain);
    }

    @Override
    public Branch insert(Branch branch) {
        var entity = new BranchEntity(branch);
        entityManager.persist(entity);
        entityManager.flush();
        return entity.toDomain();
    }
}
