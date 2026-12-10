package com.etutor.academic;

import static com.etutor.shared.security.ApiSecurityConfiguration.CAPACITY_PATH;

import com.fasterxml.jackson.databind.JsonNode;
import com.etutor.shared.security.AuthenticatedActorResolver;
import com.etutor.shared.validation.ValidIdempotencyKey;
import java.util.UUID;
import org.springframework.context.annotation.Profile;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ProblemDetail;
import org.springframework.http.ResponseEntity;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.method.annotation.MethodArgumentTypeMismatchException;
import org.springframework.web.server.ResponseStatusException;

@RestController
@Profile("runtime-db")
public class LearningGroupCapacityController {
    private final LearningGroupCapacityReader reader;
    private final LearningGroupCapacityService updates;
    private final AuthenticatedActorResolver actors;

    public LearningGroupCapacityController(LearningGroupCapacityReader reader,
            LearningGroupCapacityService updates, AuthenticatedActorResolver actors) {
        this.reader = reader;
        this.updates = updates;
        this.actors = actors;
    }

    @GetMapping(CAPACITY_PATH)
    public ResponseEntity<LearningGroupCapacityReader.Capacity> get(
            @PathVariable UUID groupId, JwtAuthenticationToken authentication) {
        var actor = actors.resolve(authentication);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(reader.read(tenantId(authentication), actor, groupId));
    }

    @PatchMapping(path = CAPACITY_PATH, consumes = "application/json")
    public ResponseEntity<LearningGroupCapacityReader.Capacity> patch(
            @PathVariable UUID groupId, JwtAuthenticationToken authentication,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key,
            @RequestBody JsonNode body) {
        var actor = actors.resolve(authentication);
        var capacity = body.path("capacity");
        var expectedCapacity = body.path("expectedCapacity");
        var revision = body.path("expectedRevision");
        if (!body.isObject() || body.size() != 3 || !positiveInt(capacity)
                || !positiveInt(expectedCapacity) || !revision.isIntegralNumber()
                || !revision.canConvertToLong() || revision.longValue() < 0) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid capacity update.");
        }
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(updates.update(
            tenantId(authentication), actor, groupId, key, expectedCapacity.intValue(),
            revision.longValue(), capacity.intValue()));
    }

    private static boolean positiveInt(JsonNode value) {
        return value.isIntegralNumber() && value.canConvertToInt() && value.intValue() > 0;
    }

    private UUID tenantId(JwtAuthenticationToken authentication) {
        var claim = authentication.getToken().getClaims().get("tenant_id");
        if (!(claim instanceof String value)) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Verified tenant claim required.");
        }
        UUID tenantId;
        try {
            tenantId = UUID.fromString(value);
        } catch (IllegalArgumentException invalid) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Verified tenant claim required.");
        }
        if (!tenantId.toString().equalsIgnoreCase(value)) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Verified tenant claim required.");
        }
        return tenantId;
    }

    @ExceptionHandler(ResponseStatusException.class)
    ProblemDetail accessError(ResponseStatusException exception) {
        return exception.getBody();
    }

    @ExceptionHandler(MethodArgumentTypeMismatchException.class)
    ProblemDetail invalidGroup() {
        return ProblemDetail.forStatusAndDetail(HttpStatus.BAD_REQUEST, "Invalid learning group ID.");
    }
}
