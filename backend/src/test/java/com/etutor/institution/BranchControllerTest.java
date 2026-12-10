package com.etutor.institution;

import com.etutor.institution.dto.*;
import com.etutor.institution.service.BranchCommands;
import jakarta.validation.Validation;
import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.AuthorityUtils;
import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

class BranchControllerTest {
    @Test void delegatesValidRequest() {
        var commands = mock(BranchCommands.class);
        var controller = new BranchController(commands);
        var actor = new UsernamePasswordAuthenticationToken("test", null, AuthorityUtils.NO_AUTHORITIES);
        var request = new BranchCreateRequest("MAIN", "Main");
        var result = new BranchResponse(UUID.randomUUID(), "MAIN", "Main", "ACTIVE", 0);
        when(commands.create(actor, "key", request)).thenReturn(result);
        assertEquals(result, controller.create(actor, "key", request));
        verify(commands).create(actor, "key", request);
    }

    @Test void validatesDto() {
        try (var factory = Validation.buildDefaultValidatorFactory()) {
            var validator = factory.getValidator();
            assertTrue(validator.validate(new BranchCreateRequest("MAIN", "Main")).isEmpty());
            assertFalse(validator.validate(new BranchCreateRequest(" ", "Main")).isEmpty());
            assertFalse(validator.validate(new BranchCreateRequest("x".repeat(41), "Main")).isEmpty());
        }
    }

    @Test void validatesIdempotencyHeader() throws Exception {
        try (var factory = Validation.buildDefaultValidatorFactory()) {
            var validator = factory.getValidator().forExecutables();
            var controller = new BranchController(mock(BranchCommands.class));
            var method = BranchController.class.getMethod("create",
                org.springframework.security.core.Authentication.class, String.class, BranchCreateRequest.class);
            var request = new BranchCreateRequest("MAIN", "Main");
            assertFalse(validator.validateParameters(controller, method, new Object[]{null, " key ", request}).isEmpty());
            assertTrue(validator.validateParameters(controller, method, new Object[]{null, "key", request}).isEmpty());
        }
    }
}
