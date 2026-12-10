package com.etutor.academic;

import static com.etutor.shared.security.ApiSecurityConfiguration.CAPACITY_PATH;

import com.etutor.shared.security.AuthenticatedActorResolver;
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
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.method.annotation.MethodArgumentTypeMismatchException;
import org.springframework.web.server.ResponseStatusException;

@RestController
@Profile("runtime-db")
public class LearningGroupCapacityController {
    private final LearningGroupCapacityReader reader;
    private final AuthenticatedActorResolver actors;

    public LearningGroupCapacityController(LearningGroupCapacityReader reader, AuthenticatedActorResolver actors) {
        this.reader = reader;
        this.actors = actors;
    }

    @GetMapping(CAPACITY_PATH)
    public ResponseEntity<LearningGroupCapacityReader.Capacity> get(
            @PathVariable UUID groupId, JwtAuthenticationToken authentication) {
        var actor = actors.resolve(authentication);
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
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(reader.read(tenantId, actor, groupId));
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
