package com.etutor.institution.service;

import com.etutor.institution.domain.Branch;
import com.etutor.institution.dto.BranchCreateRequest;
import com.etutor.institution.dto.BranchResponse;
import com.etutor.institution.mapper.BranchMapper;
import com.etutor.institution.repository.BranchRepository;
import com.etutor.onboarding.OnboardingWrites;
import java.util.List;
import java.util.UUID;
import org.springframework.context.annotation.Profile;
import org.springframework.security.core.Authentication;
import org.springframework.stereotype.Service;

@Service
@Profile("runtime-db")
public class RuntimeBranchCommands implements BranchCommands {
    private final OnboardingWrites writes;
    private final BranchRepository branches;
    private final BranchMapper mapper;

    public RuntimeBranchCommands(OnboardingWrites writes, BranchRepository branches, BranchMapper mapper) {
        this.writes = writes;
        this.branches = branches;
        this.mapper = mapper;
    }

    @Override
    public BranchResponse create(Authentication actor, String key, BranchCreateRequest request) {
        return writes.execute(actor, key, "institution.branch.create", List.of(request.code(), request.name()),
            BranchResponse.class, 201, (tenant, member) -> mapper.toResponse(branches.insert(
                new Branch(tenant, UUID.randomUUID(), request.code(), request.name(), Branch.Status.ACTIVE, 0))),
            BranchResponse::id);
    }
}
