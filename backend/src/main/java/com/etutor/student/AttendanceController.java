package com.etutor.student;

import com.etutor.student.AttendanceService.Saved;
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
@RequestMapping("/v1/attendance")
public class AttendanceController {
    private final AttendanceService attendance;

    public AttendanceController(AttendanceService attendance) {
        this.attendance = attendance;
    }

    @PostMapping("/register")
    public ResponseEntity<List<JsonNode>> register(Authentication auth, @RequestBody JsonNode body) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(attendance.register(auth,
            id(body, "branchId"), id(body, "groupId"), date(body)));
    }

    @PostMapping("/marks")
    public ResponseEntity<Saved> save(Authentication auth, @RequestBody JsonNode body,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key) {
        var marks = body.path("marks");
        if (!marks.isArray() || marks.isEmpty() || marks.size() > 1000 || body.size() != 4) throw invalid();
        var seen = new java.util.HashSet<UUID>();
        for (var item : marks) {
            var revision = item.path("revision");
            if (item.size() != 3 || !seen.add(id(item, "enrollmentId"))
                    || !revision.isIntegralNumber() || !revision.canConvertToLong() || revision.longValue() < 0
                    || !List.of("PRESENT","ABSENT","LATE","EXCUSED").contains(field(item, "mark", 7))
                    || !item.path("mark").asText().equals(item.path("mark").asText().strip())) throw invalid();
        }
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(attendance.save(auth, key,
            id(body, "branchId"), id(body, "groupId"), date(body), marks));
    }

    private static java.time.LocalDate date(JsonNode body) {
        try {
            var date = java.time.LocalDate.parse(field(body, "date", 10));
            if (date.getYear() < 1) throw invalid();
            return date;
        } catch (java.time.format.DateTimeParseException malformed) {
            throw invalid();
        }
    }

    private static String field(JsonNode body, String key, int max) {
        String value = body.path(key).textValue();
        if (value == null || value.length() > max || value.chars().anyMatch(Character::isISOControl)) throw invalid();
        return value.strip();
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
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, "Check the attendance details and try again.");
    }

}
