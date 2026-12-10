package com.etutor.institution;

import java.util.UUID;
import org.junit.jupiter.api.Test;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.AuthorityUtils;
import org.springframework.web.server.ResponseStatusException;
import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

class BranchControllerTest {
    private final BranchController.BranchCommands commands = mock(BranchController.BranchCommands.class);
    private final BranchController controller = new BranchController(commands);
    private final org.springframework.security.core.Authentication actor =
        new UsernamePasswordAuthenticationToken("test", null, AuthorityUtils.NO_AUTHORITIES);

    @Test void rejectsMissingAuthentication() {
        assertEquals(401, assertThrows(ResponseStatusException.class,
            () -> controller.create(null, "key", new BranchController.BranchCreate("MAIN", "Main"))).getStatusCode().value());
        verifyNoInteractions(commands);
    }
    @Test void rejectsBlankCodeAndPaddedKey() {
        assertEquals(400, assertThrows(ResponseStatusException.class,
            () -> controller.create(actor, "key", new BranchController.BranchCreate(" ", "Main"))).getStatusCode().value());
        assertEquals(400, assertThrows(ResponseStatusException.class,
            () -> controller.create(actor, " key ", new BranchController.BranchCreate("MAIN", "Main"))).getStatusCode().value());
        verifyNoInteractions(commands);
    }
    @Test void delegatesValidRequest() {
        var request = new BranchController.BranchCreate("MAIN", "Main");
        var result = new BranchController.BranchCreated(UUID.randomUUID(), "MAIN", "Main", "ACTIVE", 0);
        when(commands.create(actor, "key", request)).thenReturn(result);
        assertEquals(result, controller.create(actor, "key", request));
        verify(commands).create(actor, "key", request);
    }
}
