package com.etutor.finance;

import com.etutor.shared.validation.ValidIdempotencyKey;
import com.fasterxml.jackson.databind.JsonNode;
import java.math.BigDecimal;
import java.util.UUID;
import org.springframework.context.annotation.Profile;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

@RestController
@Profile("runtime-db")
public class OfflineCollectionController {
    public static final String PATH = "/v1/finance/offline-collections";

    private final OfflineCollectionCommands commands;

    public OfflineCollectionController(OfflineCollectionCommands commands) {
        this.commands = commands;
    }

    @PostMapping(path = PATH, consumes = "application/json")
    @ResponseStatus(HttpStatus.ACCEPTED)
    public OfflineCollectionCommands.PendingCollection record(Authentication actor,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key, @RequestBody JsonNode body) {
        if (!body.isObject() || body.size() != 4) {
            throw invalid();
        }
        String reference = body.path("cashReference").textValue();
        String decimal = body.path("amount").textValue();
        if (reference == null || !reference.matches("[A-Za-z0-9][A-Za-z0-9._/-]{0,63}")
                || decimal == null || !decimal.matches("[0-9]{1,15}(\\.[0-9]{1,4})?")) {
            throw invalid();
        }
        BigDecimal amount = new BigDecimal(decimal);
        if (amount.signum() <= 0) {
            throw invalid();
        }
        return commands.record(actor, key, uuid(body, "branchId"), uuid(body, "feeAccountId"), reference, amount);
    }

    private static UUID uuid(JsonNode body, String field) {
        String value = body.path(field).textValue();
        if (value != null && value.length() == 36) {
            try {
                UUID id = UUID.fromString(value);
                if (id.toString().equalsIgnoreCase(value)) {
                    return id;
                }
            } catch (IllegalArgumentException malformed) {
                throw invalid();
            }
        }
        throw invalid();
    }

    private static ResponseStatusException invalid() {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid offline cash request.");
    }
}
