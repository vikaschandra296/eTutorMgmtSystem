package com.etutor.institution;

import java.util.UUID;
import org.springframework.boot.autoconfigure.condition.ConditionalOnBean;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@ConditionalOnBean(BranchController.BranchCommands.class)
@RequestMapping("/v1/institution/branches")
public class BranchController {
    private final BranchCommands commands;

    public BranchController(BranchCommands commands) {
        this.commands = commands;
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public BranchCreated create(Authentication actor,
            @RequestHeader("Idempotency-Key") String key,
            @RequestBody BranchCreate request) {
        if (actor == null || !actor.isAuthenticated()
                || actor instanceof org.springframework.security.authentication.AnonymousAuthenticationToken) {
            throw new ResponseStatusException(HttpStatus.UNAUTHORIZED);
        }
        if (request == null || !valid(request.code(), 40)
                || !valid(request.name(), 200) || !valid(key, 128)
                || !key.equals(key.strip())) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid branch request");
        }
        return commands.create(actor, key, request);
    }

    private static boolean valid(String value, int max) {
        return value != null && !value.isBlank() && value.codePointCount(0, value.length()) <= max;
    }

    public record BranchCreate(String code, String name) {}
    public record BranchCreated(UUID id, String code, String name, String status, long version) {}

    // Implementations must verify active membership, tenant status and permission,
    // bind transaction-local tenant context, and persist idempotency and branch atomically.
    // No default implementation: the endpoint remains disabled until security and persistence exist.
    public interface BranchCommands {
        BranchCreated create(Authentication actor, String key, BranchCreate request);
    }
}
