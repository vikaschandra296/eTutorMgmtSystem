package com.etutor.onboarding;

import com.etutor.shared.validation.ValidIdempotencyKey;
import com.fasterxml.jackson.databind.JsonNode;
import jakarta.validation.Validator;
import jakarta.validation.constraints.Email;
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
public class OnboardingController {
    private static final String KEY = "Idempotency-Key";
    private static final String JSON = "application/json";

    private final OnboardingWrites writes;
    private final Validator validator;

    public OnboardingController(OnboardingWrites writes, Validator validator) {
        this.writes = writes;
        this.validator = validator;
    }

    @PostMapping(path = "/v1/platform/tenants", consumes = JSON)
    @ResponseStatus(HttpStatus.ACCEPTED)
    public OnboardingWrites.Provisioning provision(Authentication auth,
            @RequestHeader(KEY) @ValidIdempotencyKey String key, @RequestBody JsonNode body) {
        requireFields(body, "slug", "displayName");
        String slug = text(body, "slug", 63);
        if (!slug.matches("[a-z0-9][a-z0-9-]{1,62}")) {
            throw invalid();
        }
        return writes.provision(auth, key, slug, text(body, "displayName", 200));
    }

    @PostMapping("/v1/platform/tenants/{tenantId}/activation")
    public OnboardingWrites.Activation activate(Authentication auth, @PathVariable String tenantId) {
        return writes.activate(auth, uuid(tenantId));
    }

    @PostMapping(path = "/v1/platform/tenants/{tenantId}/first-admin-invitation", consumes = JSON)
    @ResponseStatus(HttpStatus.ACCEPTED)
    public OnboardingWrites.Bootstrap bootstrapAdministrator(Authentication auth, @PathVariable String tenantId,
            @RequestBody JsonNode body) {
        return writes.bootstrapAdministrator(auth, uuid(tenantId), invitationEmail(body));
    }

    @PostMapping(path = "/v1/institution/admin-invitations", consumes = JSON)
    @ResponseStatus(HttpStatus.ACCEPTED)
    public OnboardingWrites.Invitation invite(Authentication auth,
            @RequestHeader(KEY) @ValidIdempotencyKey String key, @RequestBody JsonNode body) {
        return writes.invite(auth, key, invitationEmail(body));
    }

    @PostMapping("/v1/institution/admin-invitations/{invitationId}/reissue")
    @ResponseStatus(HttpStatus.ACCEPTED)
    public OnboardingWrites.Invitation reissueInvitation(Authentication auth, @PathVariable String invitationId,
            @RequestHeader(KEY) @ValidIdempotencyKey String key) {
        return writes.reissueInvitation(auth, key, uuid(invitationId));
    }

    @PostMapping("/v1/institution/admin-invitations/{invitationId}/acceptance")
    public OnboardingWrites.Acceptance acceptInvitation(Authentication auth, @PathVariable String invitationId) {
        return writes.acceptInvitation(auth, uuid(invitationId));
    }

    @PostMapping(path = "/v1/academic/academic-years", consumes = JSON)
    @ResponseStatus(HttpStatus.CREATED)
    public OnboardingWrites.Receipt createYear(Authentication auth,
            @RequestHeader(KEY) @ValidIdempotencyKey String key, @RequestBody JsonNode body) {
        requireFields(body, "code", "startsOn", "endsOn");
        LocalDate starts = date(body, "startsOn");
        LocalDate ends = date(body, "endsOn");
        if (ends.isBefore(starts)) {
            throw invalid();
        }
        return writes.createYear(auth, key, text(body, "code", 40), starts, ends);
    }

    @PostMapping(path = "/v1/academic/programs", consumes = JSON)
    @ResponseStatus(HttpStatus.CREATED)
    public OnboardingWrites.Created createProgram(Authentication auth,
            @RequestHeader(KEY) @ValidIdempotencyKey String key, @RequestBody JsonNode body) {
        requireFields(body, "code", "name", "kind");
        String kind = text(body, "kind", 8);
        if (!kind.equals("SCHOOL") && !kind.equals("COACHING")) {
            throw invalid();
        }
        return writes.createProgram(auth, key, text(body, "code", 40), text(body, "name", 200), kind);
    }

    @PostMapping(path = "/v1/academic/learning-groups", consumes = JSON)
    @ResponseStatus(HttpStatus.CREATED)
    public OnboardingWrites.Created createGroup(Authentication auth,
            @RequestHeader(KEY) @ValidIdempotencyKey String key, @RequestBody JsonNode body) {
        requireFields(body, "branchId", "yearId", "programId", "code", "capacity");
        var capacity = body.path("capacity");
        if (!capacity.isIntegralNumber() || !capacity.canConvertToInt() || capacity.intValue() < 1) {
            throw invalid();
        }
        return writes.createGroup(auth, key, uuid(body, "branchId"), uuid(body, "yearId"),
            uuid(body, "programId"), text(body, "code", 40), capacity.intValue());
    }

    private String invitationEmail(JsonNode body) {
        requireFields(body, "email");
        String email = text(body, "email", 254);
        if (!validator.validate(new InvitationEmail(email)).isEmpty()) {
            throw invalid();
        }
        return email;
    }

    private record InvitationEmail(@Email String address) {}

    private static void requireFields(JsonNode body, String... fields) {
        if (!body.isObject() || body.size() != fields.length) {
            throw invalid();
        }
        for (String field : fields) {
            if (!body.hasNonNull(field)) {
                throw invalid();
            }
        }
    }

    private static String text(JsonNode body, String field, int maximum) {
        var node = body.path(field);
        String value = node.textValue();
        if (value == null || value.isBlank() || value.indexOf(0) >= 0
                || value.codePointCount(0, value.length()) > maximum) {
            throw invalid();
        }
        return value;
    }

    private static LocalDate date(JsonNode body, String field) {
        String value = text(body, field, 10);
        try {
            var date = LocalDate.parse(value);
            if (date.getYear() > 0 && value.equals(date.toString())) {
                return date;
            }
        } catch (DateTimeParseException invalid) {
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
        } catch (IllegalArgumentException invalid) {
            throw invalid();
        }
        throw invalid();
    }

    private static ResponseStatusException invalid() {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid setup request.");
    }
}
