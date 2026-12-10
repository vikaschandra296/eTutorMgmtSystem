package com.etutor.shared.security;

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
}
