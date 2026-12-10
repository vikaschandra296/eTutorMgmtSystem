package com.etutor.shared.security;

import java.util.UUID;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;
import org.springframework.security.authentication.AuthenticationCredentialsNotFoundException;
import org.springframework.security.core.Authentication;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.stereotype.Component;

@Component
public class AuthenticatedActorResolver {
    public AuthenticatedActor resolve(Authentication authentication) {
        if (!(authentication instanceof JwtAuthenticationToken jwt)
                || !jwt.isAuthenticated() || jwt.getToken().getIssuer() == null
                || jwt.getToken().getSubject() == null || jwt.getToken().getSubject().isBlank()) {
            throw new AuthenticationCredentialsNotFoundException("Verified identity required");
        }
        return new AuthenticatedActor(jwt.getToken().getIssuer().toString(), jwt.getToken().getSubject());
    }

    public UUID tenantId(Authentication authentication) {
        resolve(authentication);
        var jwt = (JwtAuthenticationToken) authentication;
        if (jwt.getToken().getClaims().get("tenant_id") instanceof String value) {
            try {
                UUID tenant = UUID.fromString(value);
                if (tenant.toString().equalsIgnoreCase(value)) {
                    return tenant;
                }
            } catch (IllegalArgumentException invalid) {
                // Reject malformed claims through the same response as missing claims.
            }
        }
        throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Verified tenant claim required.");
    }
}
