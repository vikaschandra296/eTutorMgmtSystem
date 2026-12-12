package com.etutor.academic;

import com.etutor.shared.validation.ValidIdempotencyKey;

import com.fasterxml.jackson.databind.JsonNode;
import java.util.List;
import java.util.UUID;
import org.springframework.context.annotation.Profile;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@Profile("runtime-db")
@RequestMapping("/v1/academic/timetable")
public class TimetableController {
    private final TimetableService timetable;

    public TimetableController(TimetableService timetable) {
        this.timetable = timetable;
    }

    @PostMapping
    public ResponseEntity<JsonNode> plan(Authentication auth, @RequestBody JsonNode body) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(timetable.plan(auth, id(body, "branchId")));
    }

    @PostMapping("/change")
    public ResponseEntity<TimetableService.Change> change(Authentication auth, @RequestBody JsonNode body,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key) {
        UUID branch = id(body, "branchId");
        String action = field(body, "action", 32);
        if (List.of("EDIT_TEACHER", "REMOVE_PERIOD", "RESCHEDULE").contains(action)) {
            id(body, "id");
            var revision = body.path("revision");
            if (!revision.isIntegralNumber() || !revision.canConvertToLong() || revision.longValue() < 1) throw invalid();
        }
        switch (action) {
            case "CREATE_TEACHER", "EDIT_TEACHER" -> {
                if (action.equals("CREATE_TEACHER")) {
                    if (body.size() != 5 || !field(body, "code", 32).matches("[a-zA-Z0-9][a-zA-Z0-9._-]*")) throw invalid();
                } else if (body.size() != 7 || !body.path("active").isBoolean()) throw invalid();
                if (field(body, "name", 120).isBlank()) throw invalid();
                String email = field(body, "email", 254);
                if (!email.isEmpty() && !email.matches("[^@\\s]+@[^@\\s]+")) throw invalid();
            }
            case "ASSIGN" -> {
                id(body, "teacherId");
                id(body, "groupId");
                if (body.size() != 5 || field(body, "subject", 100).isBlank()) throw invalid();
            }
            case "UNASSIGN" -> {
                id(body, "id");
                if (body.size() != 3) throw invalid();
            }
            case "REMOVE_PERIOD" -> {
                if (body.size() != 4) throw invalid();
            }
            case "SCHEDULE", "RESCHEDULE" -> {
                id(body, "assignmentId");
                String start = field(body, "start", 5);
                String end = field(body, "end", 5);
                String time = "([01][0-9]|2[0-3]):[0-5][0-9]";
                if (body.size() != (action.equals("SCHEDULE") ? 7 : 9)
                        || !body.path("day").isInt() || body.path("day").asInt() < 1 || body.path("day").asInt() > 7
                        || !start.matches(time) || !end.matches(time) || start.compareTo(end) >= 0
                        || field(body, "room", 64).isBlank()) throw invalid();
            }
            default -> throw invalid();
        }
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(timetable.change(auth, key, branch, body));
    }

    private static String field(JsonNode body, String key, int max) {
        String value = body.path(key).textValue();
        if (value == null || value.length() > max || value.chars().anyMatch(Character::isISOControl)) throw invalid();
        if (!value.equals(value.strip())) throw invalid();
        return value;
    }

    private static UUID id(JsonNode body, String key) {
        String value = field(body, key, 36);
        try {
            UUID result = UUID.fromString(value);
            if (result.toString().equalsIgnoreCase(value)) return result;
        } catch (IllegalArgumentException malformed) {
            throw invalid();
        }
        throw invalid();
    }

    private static ResponseStatusException invalid() {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, "Check the timetable details and try again.");
    }

}
