package com.etutor.institution.mapper;

import com.etutor.institution.domain.Branch;
import com.etutor.institution.dto.BranchResponse;
import org.springframework.stereotype.Component;

@Component
public class BranchMapper {
    public BranchResponse toResponse(Branch branch) {
        return new BranchResponse(branch.id(), branch.code(), branch.name(),
            branch.status().name(), branch.version());
    }
}
