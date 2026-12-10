package com.etutor.shared.security;

import java.time.Instant;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.springframework.security.oauth2.jwt.Jwt;
import static org.junit.jupiter.api.Assertions.*;

class JwtAudienceValidatorTest {
    private final JwtAudienceValidator validator = new JwtAudienceValidator("etutor-api");

    private Jwt token(String audience, boolean expiration, String subject) {
        var builder = Jwt.withTokenValue("test").header("alg", "RS256")
            .audience(List.of(audience)).subject(subject);
        if (expiration) builder.expiresAt(Instant.now().plusSeconds(60));
        return builder.build();
    }

    @Test void acceptsRequiredClaims() {
        assertFalse(validator.validate(token("etutor-api", true, "actor")).hasErrors());
    }

    @Test void rejectsWrongAudience() {
        assertTrue(validator.validate(token("other-api", true, "actor")).hasErrors());
    }

    @Test void rejectsMissingExpiration() {
        assertTrue(validator.validate(token("etutor-api", false, "actor")).hasErrors());
    }

    @Test void rejectsBlankSubject() {
        assertTrue(validator.validate(token("etutor-api", true, " ")).hasErrors());
    }

    @Test void rejectsBlankConfiguration() {
        assertThrows(IllegalArgumentException.class, () -> new JwtAudienceValidator(" "));
    }
}
