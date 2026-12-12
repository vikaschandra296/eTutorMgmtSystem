package com.etutor.academic;

import com.etutor.shared.validation.ValidIdempotencyKey;

import com.fasterxml.jackson.databind.JsonNode;
import java.time.LocalDate;
import java.time.YearMonth;
import java.time.format.DateTimeParseException;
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
@RequestMapping("/v1/academic/homework")
public class HomeworkController {
    private final HomeworkService homework;

    public HomeworkController(HomeworkService homework) {
        this.homework = homework;
    }

    @PostMapping
    public ResponseEntity<JsonNode> month(Authentication auth, @RequestBody JsonNode body) {
        String value = field(body, "month", 7);
        if (!value.matches("[0-9]{4}-[0-9]{2}") || value.startsWith("0000")) throw invalid();
        try {
            return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(
                homework.plan(auth, id(body, "branchId"), YearMonth.parse(value).atDay(1), body.has("id") ? id(body, "id") : null));
        } catch (DateTimeParseException malformed) {
            throw invalid();
        }
    }

    @PostMapping("/change")
    public ResponseEntity<HomeworkService.Change> change(Authentication auth, @RequestBody JsonNode body,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key) {
        UUID branch = id(body, "branchId");
        String action = field(body, "action", 10);
        int fields = switch (action) {
            case "CREATE" -> 7;
            case "EDIT" -> 9;
            case "PUBLISH" -> 4;
            case "COMPLETE" -> 5;
            default -> throw invalid();
        };
        if (body.size()!=fields) throw invalid();
        if (!action.equals("CREATE")) {
            id(body, "id");
            var revision = body.path("revision");
            if (!revision.isIntegralNumber() || !revision.canConvertToLong() || revision.longValue()<1) throw invalid();
        }
        if (action.equals("CREATE") || action.equals("EDIT")) {
            id(body, "groupId");
            date(body, "due");
            if (field(body,"subject",100).isBlank() || field(body,"title",120).isBlank()) throw invalid();
            var instructions = body.path("instructions").textValue();
            if (instructions == null || instructions.isBlank() || instructions.length()>2000
                    || instructions.chars().anyMatch(ch -> Character.isISOControl(ch) && ch!='\n' && ch!='\r' && ch!='\t')) {
                throw invalid();
            }
        }
        if (action.equals("COMPLETE")) {
            var marks = body.path("marks");
            if (!marks.isArray() || marks.isEmpty() || marks.size()>500) throw invalid();
            var seen = new java.util.HashSet<UUID>();
            for (var mark : marks) {
                if (mark.size()!=2 || !seen.add(id(mark,"id")) || !mark.path("completed").isBoolean()) throw invalid();
            }
        }
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(homework.change(auth,key,branch,body));
    }

    private static LocalDate date(JsonNode body, String key) {
        String value = field(body, key, 10);
        if (!value.matches("[0-9]{4}-[0-9]{2}-[0-9]{2}") || value.startsWith("0000")) throw invalid();
        try {
            return LocalDate.parse(value);
        } catch (DateTimeParseException malformed) {
            throw invalid();
        }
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
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, "Check the homework details and try again.");
    }

}
