package com.etutor.institution;

import com.etutor.institution.dto.BranchCreateRequest;
import com.etutor.institution.dto.BranchResponse;
import com.etutor.institution.service.BranchCommands;
import com.etutor.shared.validation.ValidIdempotencyKey;
import jakarta.validation.Valid;
import org.springframework.boot.autoconfigure.condition.ConditionalOnBean;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;

@RestController
@ConditionalOnBean(BranchCommands.class)
@RequestMapping("/v1/institution/branches")
public class BranchController {
    private final BranchCommands commands;

    public BranchController(BranchCommands commands) {
        this.commands = commands;
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public BranchResponse create(Authentication actor,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key,
            @Valid @RequestBody BranchCreateRequest request) {
        return commands.create(actor, key, request);
    }
}
