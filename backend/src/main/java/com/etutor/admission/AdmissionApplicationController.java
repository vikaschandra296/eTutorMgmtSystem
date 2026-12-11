package com.etutor.admission;

import com.etutor.admission.AdmissionApplicationCommands.Decision;
import com.etutor.shared.validation.ValidIdempotencyKey;
import com.fasterxml.jackson.databind.JsonNode;
import java.time.LocalDate;
import java.time.format.DateTimeParseException;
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

    @PostMapping(path = "/v1/admissions/applications/{applicationId}/seat-reservation", consumes = "application/json")
    public AdmissionApplicationCommands.Reservation reserve(Authentication actor, @PathVariable String applicationId,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key, @RequestBody JsonNode body) {
        long version = expectedVersion(body, 2);
        return commands.reserve(actor, key, uuid(body, "branchId"), uuid(applicationId), version);
    }

    @PostMapping(path = "/v1/admissions/applications/{applicationId}/enrollment", consumes = "application/json")
    @ResponseStatus(HttpStatus.ACCEPTED)
    public AdmissionApplicationCommands.Enrollment enroll(Authentication actor, @PathVariable String applicationId,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key, @RequestBody JsonNode body) {
        long version = expectedVersion(body, 4);
        return commands.enroll(actor, key, uuid(body, "branchId"), uuid(applicationId), version,
            text(body, "studentNo", 64), date(body, "startsOn"));
    }

    @PostMapping(path = "/v1/admissions/applications/{applicationId}/fee-initialization", consumes = "application/json")
    public AdmissionApplicationCommands.FeeInitialization initializeFees(Authentication actor,
            @PathVariable String applicationId, @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key,
            @RequestBody JsonNode body) {
        long version = expectedVersion(body, 3);
        return commands.initializeFees(actor, key, uuid(body, "branchId"), uuid(applicationId), version,
            uuid(body, "feeStructureId"));
    }

    private AdmissionApplicationCommands.Transitioned transition(Authentication actor, String applicationId,
            String key, JsonNode body, Decision decision) {
        long version = expectedVersion(body, 2);
        return commands.transition(actor, key, uuid(body, "branchId"), uuid(applicationId), version, decision);
    }

    private static long expectedVersion(JsonNode body, int fieldCount) {
        var version = body.path("expectedVersion");
        if (!body.isObject() || body.size() != fieldCount || !version.isIntegralNumber()
                || !version.canConvertToLong() || version.longValue() < 0 || version.longValue() == Long.MAX_VALUE) {
            throw invalid();
        }
        return version.longValue();
    }

    private static LocalDate date(JsonNode body, String field) {
        String value = text(body, field, 10);
        try {
            var date = LocalDate.parse(value);
            if (date.getYear() > 0 && value.equals(date.toString())) {
                return date;
            }
        } catch (DateTimeParseException malformed) {
            throw invalid();
        }
        throw invalid();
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
