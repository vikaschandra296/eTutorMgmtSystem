package com.etutor.finance;

import com.etutor.shared.validation.ValidIdempotencyKey;
import com.fasterxml.jackson.databind.JsonNode;
import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.format.DateTimeParseException;
import java.util.UUID;
import org.springframework.context.annotation.Profile;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.PathVariable;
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
    public static final String APPROVAL_PATH = PATH + "/{paymentId}/approval";

    public static final String ALLOCATION_PATH = PATH + "/{paymentId}/allocation-requests";
    public static final String ALLOCATION_APPROVAL_PATH = PATH + "/allocation-requests/{requestId}/approval";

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
        if (reference == null || !reference.matches("[A-Za-z0-9][A-Za-z0-9._/-]{0,63}")) {
            throw invalid();
        }
        return commands.record(actor, key, uuid(body, "branchId"), uuid(body, "feeAccountId"), reference, amount(body));
    }

    @PostMapping(path = APPROVAL_PATH, consumes = "application/json")
    public OfflineCollectionCommands.ApprovedCollection approve(Authentication actor, @PathVariable String paymentId,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key, @RequestBody JsonNode body) {
        if (!body.isObject() || body.size() != 2) {
            throw invalid();
        }
        return commands.approve(actor, key, uuid(body, "branchId"), uuid(paymentId), effectiveDate(body));
    }

    @PostMapping(path = ALLOCATION_PATH, consumes = "application/json")
    @ResponseStatus(HttpStatus.ACCEPTED)
    public OfflineCollectionCommands.PendingAllocation requestAllocation(Authentication actor, @PathVariable String paymentId,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key, @RequestBody JsonNode body) {
        if (!body.isObject() || body.size() != 4) {
            throw invalid();
        }
        return commands.requestAllocation(actor, key, uuid(body, "branchId"), uuid(paymentId),
            uuid(body, "demandId"), amount(body), effectiveDate(body));
    }

    @PostMapping(path = ALLOCATION_APPROVAL_PATH, consumes = "application/json")
    public OfflineCollectionCommands.PostedAllocation approveAllocation(Authentication actor, @PathVariable String requestId,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key, @RequestBody JsonNode body) {
        if (!body.isObject() || body.size() != 1) {
            throw invalid();
        }
        return commands.approveAllocation(actor, key, uuid(body, "branchId"), uuid(requestId));
    }

    private static BigDecimal amount(JsonNode body) {
        String decimal = body.path("amount").textValue();
        if (decimal == null || !decimal.matches("[0-9]{1,15}(\\.[0-9]{1,4})?")) {
            throw invalid();
        }
        BigDecimal amount = new BigDecimal(decimal);
        if (amount.signum() <= 0) {
            throw invalid();
        }
        return amount.setScale(4);
    }

    private static LocalDate effectiveDate(JsonNode body) {
        String value = body.path("effectiveOn").textValue();
        if (value == null || value.length() != 10) {
            throw invalid();
        }
        try {
            LocalDate effectiveOn = LocalDate.parse(value);
            if (effectiveOn.getYear() < 1 || !effectiveOn.toString().equals(value)) {
                throw invalid();
            }
            return effectiveOn;
        } catch (DateTimeParseException malformed) {
            throw invalid();
        }
    }

    private static UUID uuid(JsonNode body, String field) {
        return uuid(body.path(field).textValue());
    }

    private static UUID uuid(String value) {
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
