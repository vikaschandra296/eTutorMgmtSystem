package com.etutor.notification;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.UUID;

final class ResendInvitationEmailProvider implements InvitationEmailProvider {
    private static final URI ENDPOINT = URI.create("https://api.resend.com/emails");

    private final HttpClient client;
    private final ObjectMapper json;
    private final String apiKey;
    private final String sender;

    ResendInvitationEmailProvider(HttpClient client, ObjectMapper json, String apiKey, String sender) {
        if (apiKey.isBlank() || sender.isBlank() || sender.contains("\r") || sender.contains("\n")) {
            throw new IllegalArgumentException("Invitation email credentials and sender must be configured");
        }
        this.client = client;
        this.json = json;
        this.apiKey = apiKey;
        this.sender = sender;
    }

    @Override
    public Outcome send(UUID tenant, UUID event, String recipient, URI acceptanceLink) {
        var request = request(tenant, event, recipient, acceptanceLink);
        try {
            int status = client.send(request, HttpResponse.BodyHandlers.discarding()).statusCode();
            if (status >= 200 && status < 300) {
                return Outcome.SENT;
            }
            if (status == 429 || status == 408 || status == 409 || status >= 500) {
                return Outcome.RETRY;
            }
            return Outcome.FAILED;
        } catch (InterruptedException interrupted) {
            Thread.currentThread().interrupt();
            return Outcome.RETRY;
        } catch (IOException transportFailure) {
            return Outcome.RETRY;
        }
    }

    HttpRequest request(UUID tenant, UUID event, String recipient, URI acceptanceLink) {
        String payload;
        try {
            payload = json.writeValueAsString(Map.of(
                "from", sender,
                "to", List.of(recipient),
                "subject", "Accept your eTutor administrator invitation",
                "text", "Sign in with this email address to accept your school administrator invitation.\n\n"
                    + acceptanceLink.toASCIIString() + "\n\n"
                    + "If you did not expect this invitation, you can ignore this email."));
        } catch (JsonProcessingException failure) {
            throw new IllegalStateException("Could not build invitation email", failure);
        }
        return HttpRequest.newBuilder(ENDPOINT).timeout(Duration.ofSeconds(15))
            .header("Authorization", "Bearer " + apiKey)
            .header("Content-Type", "application/json")
            .header("Idempotency-Key", "admin-invitation/" + tenant + "/" + event)
            .POST(HttpRequest.BodyPublishers.ofString(payload))
            .build();
    }
}
