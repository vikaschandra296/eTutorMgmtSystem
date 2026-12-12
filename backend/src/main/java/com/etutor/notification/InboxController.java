package com.etutor.notification;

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
@RequestMapping("/v1/notifications")
public class InboxController {
    private final InboxService inbox;

    public InboxController(InboxService inbox) {
        this.inbox = inbox;
    }

    @PostMapping
    public ResponseEntity<JsonNode> inbox(Authentication auth, @RequestBody JsonNode body) {
        String category = field(body, "category", 10);
        String action = field(body, "action", 10);
        var offset = body.path("offset");
        if (!List.of("ALL","UNREAD","SNOOZED","PAYMENT","FEES","ADMISSION","ABSENCE").contains(category)
                || !List.of("LIST","READ","UNREAD","SNOOZE").contains(action)
                || !offset.isInt() || offset.asInt() < 0 || offset.asInt() % 25 != 0) throw invalid();
        String key = action.equals("LIST") ? null : field(body, "key", 180);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(inbox.inbox(auth,
            id(body, "branchId"), category, action, key, offset.asInt()));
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
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, "Check the inbox details and try again.");
    }

}
