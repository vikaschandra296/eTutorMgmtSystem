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
@RequestMapping("/v1/academic/exams")
public class ExamController {
    private final ExamService exams;

    public ExamController(ExamService exams) {
        this.exams = exams;
    }

    @PostMapping
    public ResponseEntity<JsonNode> plan(Authentication auth, @RequestBody JsonNode body) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(exams.plan(auth, id(body, "branchId")));
    }

    @PostMapping("/change")
    public ResponseEntity<ExamService.Change> change(Authentication auth, @RequestBody JsonNode body,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key) {
        UUID branch = id(body, "branchId");
        String action = field(body, "action", 32);
        // Validate the exact fields consumed by PostgreSQL.
        int fields = switch (action) {
            case "SCHEDULE" -> 11;
            case "ROSTER", "PUBLISH" -> 4;
            case "MARK" -> 5;
            default -> throw invalid();
        };
        if (body.size()!=fields) throw invalid();
        switch (action) {
            case "SCHEDULE" -> {
                id(body, "groupId");
                if (field(body, "title", 100).isBlank() || field(body, "subject", 100).isBlank()
                        || field(body, "room", 64).isBlank()) throw invalid();
                String date = field(body, "date", 10);
                try {
                    if (!date.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}") || java.time.LocalDate.parse(date).getYear()<1) throw invalid();
                } catch (java.time.format.DateTimeParseException malformed) {
                    throw invalid();
                }
                String start = field(body, "start", 5);
                String end = field(body, "end", 5);
                String time = "([01][0-9]|2[0-3]):[0-5][0-9]";
                var maximum = points(body, "max");
                if (!start.matches(time) || !end.matches(time) || start.compareTo(end)>=0
                        || maximum.signum()==0 || points(body, "pass").compareTo(maximum)>0) throw invalid();
            }
            case "ROSTER", "MARK", "PUBLISH" -> {
                id(body, "id");
                var revision = body.path("revision");
                if (!revision.isIntegralNumber() || !revision.canConvertToLong() || revision.longValue()<1) throw invalid();
                if (action.equals("MARK")) {
                    var marks = body.path("marks");
                    if (!marks.isArray() || marks.isEmpty() || marks.size()>500) throw invalid();
                    var seen = new java.util.HashSet<UUID>();
                    for (var row : marks) {
                        if (row.size()!=3 || !seen.add(id(row,"id")) || !row.path("absent").isBoolean()) throw invalid();
                        if (row.path("absent").asBoolean()) {
                            if (!row.path("score").isNull()) throw invalid();
                        } else points(row, "score");
                    }
                }
            }
            default -> throw invalid();
        }
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(exams.change(auth, key, branch, body));
    }

    private static java.math.BigDecimal points(JsonNode body, String key) {
        String value = field(body,key,9);
        if (!value.matches("[0-9]{1,6}([.][0-9]{1,2})?")) throw invalid();
        return new java.math.BigDecimal(value);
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
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, "Check the exam details and try again.");
    }

}
