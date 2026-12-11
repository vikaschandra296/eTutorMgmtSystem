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
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.Authentication;
import org.springframework.stereotype.Service;

@Service
@Profile("runtime-db")
public class RuntimeBranchCommands implements BranchCommands {
    private final OnboardingWrites writes;
    private final BranchRepository branches;
    private final BranchMapper mapper;
    private final JdbcTemplate jdbc;

    public RuntimeBranchCommands(OnboardingWrites writes, BranchRepository branches, BranchMapper mapper, JdbcTemplate jdbc) {
        this.writes = writes;
        this.branches = branches;
        this.mapper = mapper;
        this.jdbc = jdbc;
    }

    @Override
    public BranchResponse create(Authentication actor, String key, BranchCreateRequest request) {
        return writes.execute(actor, key, "institution.branch.create", List.of(request.code(), request.name()),
            BranchResponse.class, 201, (tenant, member) -> {
                var branch = branches.insert(
                    new Branch(tenant, UUID.randomUUID(), request.code(), request.name(), Branch.Status.ACTIVE, 0));
                jdbc.update("INSERT INTO iam.branch_grant (tenant_id, membership_id, branch_id) VALUES (?, ?, ?)",
                    tenant, member, branch.id());
                return mapper.toResponse(branch);
            }, BranchResponse::id);
    }
}
