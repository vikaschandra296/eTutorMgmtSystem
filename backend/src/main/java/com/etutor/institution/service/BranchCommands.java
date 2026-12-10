package com.etutor.institution.service;
import com.etutor.institution.dto.BranchCreateRequest;
import com.etutor.institution.dto.BranchResponse;
import org.springframework.security.core.Authentication;
public interface BranchCommands {
    // Verify active membership, tenant and permission; bind transaction-local context.
    // Persist branch and idempotency atomically. Never trust client tenant identity.
    BranchResponse create(Authentication actor, String key, BranchCreateRequest request);
}
