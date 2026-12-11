package com.etutor.admission;

import com.etutor.admission.AdmissionApplicationCommands.Decision;
import com.etutor.shared.validation.ValidIdempotencyKey;
import com.fasterxml.jackson.databind.JsonNode;
import java.util.UUID;
import org.springframework.context.annotation.Profile;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

@RestController
@Profile("runtime-db")
public class AdmissionApplicationController {
    private final AdmissionApplicationCommands commands;

    public AdmissionApplicationController(AdmissionApplicationCommands commands) {
        this.commands = commands;
    }

    @PostMapping(path = "/v1/admissions/applications", consumes = "application/json")
    @ResponseStatus(HttpStatus.CREATED)
    public AdmissionApplicationCommands.Created create(Authentication actor,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key, @RequestBody JsonNode body) {
        if (!body.isObject() || body.size() != 4) {
            throw invalid();
        }
        return commands.create(actor, key, uuid(body, "branchId"), uuid(body, "groupId"),
            text(body, "applicationNo", 64), text(body, "applicantName", 200));
    }

    @PostMapping(path = "/v1/admissions/applications/{applicationId}/submission", consumes = "application/json")
    public AdmissionApplicationCommands.Transitioned submit(Authentication actor, @PathVariable String applicationId,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key, @RequestBody JsonNode body) {
        return transition(actor, applicationId, key, body, Decision.SUBMIT);
    }

    @PostMapping(path = "/v1/admissions/applications/{applicationId}/review", consumes = "application/json")
    public AdmissionApplicationCommands.Transitioned review(Authentication actor, @PathVariable String applicationId,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key, @RequestBody JsonNode body) {
        return transition(actor, applicationId, key, body, Decision.REVIEW);
    }

    @PostMapping(path = "/v1/admissions/applications/{applicationId}/approval", consumes = "application/json")
    public AdmissionApplicationCommands.Transitioned approve(Authentication actor, @PathVariable String applicationId,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key, @RequestBody JsonNode body) {
        return transition(actor, applicationId, key, body, Decision.APPROVE);
    }

    private AdmissionApplicationCommands.Transitioned transition(Authentication actor, String applicationId,
            String key, JsonNode body, Decision decision) {
        var version = body.path("expectedVersion");
        if (!body.isObject() || body.size() != 2 || !version.isIntegralNumber()
                || !version.canConvertToLong() || version.longValue() < 0 || version.longValue() == Long.MAX_VALUE) {
            throw invalid();
        }
        return commands.transition(actor, key, uuid(body, "branchId"), uuid(applicationId),
            version.longValue(), decision);
    }

    private static UUID uuid(JsonNode body, String field) {
        return uuid(text(body, field, 36));
    }

    private static UUID uuid(String value) {
        try {
            UUID id = UUID.fromString(value);
            if (id.toString().equalsIgnoreCase(value)) {
                return id;
            }
        } catch (IllegalArgumentException malformed) {
            throw invalid();
        }
        throw invalid();
    }

    private static String text(JsonNode body, String field, int limit) {
        String value = body.path(field).textValue();
        if (value == null || value.isBlank() || value.indexOf(0) >= 0
                || value.codePointCount(0, value.length()) > limit) {
            throw invalid();
        }
        return value;
    }

    private static ResponseStatusException invalid() {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid admission application.");
    }
}
