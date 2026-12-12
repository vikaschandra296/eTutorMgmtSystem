package com.etutor.finance;

import com.etutor.finance.FeeReliefService.Result;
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
@RequestMapping("/v1/finance/relief")
public class FeeReliefController {
    private final FeeReliefService relief;

    public FeeReliefController(FeeReliefService relief) {
        this.relief = relief;
    }

    @PostMapping
    public ResponseEntity<Result> request(Authentication auth, @RequestBody JsonNode body,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key) {
        String category = field(body, "category", 11);
        String basis = field(body, "basis", 7);
        String value = field(body, "value", 20);
        String reason = field(body, "reason", 250);
        if (body.size() != 7 || reason.isBlank() || !List.of("CONCESSION","DISCOUNT","SCHOLARSHIP").contains(category)
                || !List.of("FIXED","PERCENT").contains(basis) || !value.matches("[0-9]{1,15}([.][0-9]{1,4})?")) throw invalid();
        var amount = new java.math.BigDecimal(value).setScale(4);
        if (amount.signum() <= 0 || (basis.equals("PERCENT") && amount.compareTo(java.math.BigDecimal.valueOf(100)) > 0)) {
            throw invalid();
        }
        var result = relief.request(auth, key, id(body, "branchId"), id(body, "feeAccountId"),
            id(body, "demandId"), category, basis, amount, reason);
        return ResponseEntity.accepted().cacheControl(CacheControl.noStore()).body(result);
    }

    @PostMapping("/decision")
    public ResponseEntity<Result> decide(Authentication auth, @RequestBody JsonNode body,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key) {
        String decision = field(body, "decision", 8);
        if (body.size() != 4 || !List.of("APPROVED","REJECTED").contains(decision)) throw invalid();
        var result = relief.decide(auth, key, id(body, "branchId"), id(body, "feeAccountId"),
            id(body, "requestId"), decision);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(result);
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
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, "Check the relief details and try again.");
    }

}
