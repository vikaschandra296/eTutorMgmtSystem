package com.etutor.academic;

import com.etutor.shared.validation.ValidIdempotencyKey;

import com.fasterxml.jackson.databind.JsonNode;
import java.util.List;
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
@RequestMapping("/v1/academic/calendar")
public class CalendarController {
    private final CalendarService calendar;

    public CalendarController(CalendarService calendar) {
        this.calendar = calendar;
    }

    @PostMapping
    public ResponseEntity<JsonNode> month(Authentication auth, @RequestBody JsonNode body) {
        String value = field(body, "month", 7);
        if (!value.matches("[0-9]{4}-[0-9]{2}") || value.startsWith("0000")) throw invalid();
        try {
            return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(
                calendar.plan(auth, id(body, "branchId"), YearMonth.parse(value).atDay(1)));
        } catch (DateTimeParseException malformed) {
            throw invalid();
        }
    }

    @PostMapping("/entry")
    public ResponseEntity<CalendarService.Saved> save(Authentication auth, @RequestBody JsonNode body,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key) {
        UUID branch = id(body, "branchId");
        UUID target = body.has("id") ? id(body, "id") : null;
        var revision = body.path("revision");
        if (!revision.isIntegralNumber() || !revision.canConvertToLong() ||
                (target == null ? revision.longValue()!=0 : revision.longValue()<1) ||
                !body.path("cancelled").isBoolean()) throw invalid();
        CalendarService.Entry entry;
        if (body.path("cancelled").asBoolean()) {
            if (target == null || body.size()!=4) throw invalid();
            entry = new CalendarService.Entry(target, revision.longValue(), null, null, null, null, null, null, true);
        } else {
            String category = field(body, "category", 7);
            String title = field(body, "title", 120);
            LocalDate start = date(body, "start");
            LocalDate end = date(body, "end");
            if (body.size()!=(target == null ? 9 : 10) || title.isBlank() || end.isBefore(start)
                    || !List.of("HOLIDAY","CLOSURE","EVENT").contains(category)) throw invalid();
            entry = new CalendarService.Entry(target, revision.longValue(), id(body, "yearId"), category, title,
                start, end, field(body, "description", 500), false);
        }
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(calendar.save(auth, key, branch, entry));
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
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, "Check the calendar details and try again.");
    }

}
