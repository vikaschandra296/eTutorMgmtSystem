package com.etutor.notification;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.io.ByteArrayOutputStream;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.nio.ByteBuffer;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.Flow;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.mock;

class ResendInvitationEmailProviderTest {
    @Test
    void buildsProviderRequestWithStableScopedDeduplicationKeyAndInvitationLink() throws Exception {
        var json = new ObjectMapper();
        var provider = new ResendInvitationEmailProvider(mock(HttpClient.class), json, "test-key", "school@example.invalid");
        UUID tenant = UUID.randomUUID();
        UUID event = UUID.randomUUID();
        URI link = URI.create("https://school.example.invalid/accept?tenantId=" + tenant + "&invitationId=" + event);
        var request = provider.request(tenant, event, "recipient@example.invalid", link);

        assertEquals("https://api.resend.com/emails", request.uri().toString());
        assertEquals("POST", request.method());
        assertEquals("Bearer test-key", request.headers().firstValue("Authorization").orElseThrow());
        assertEquals("admin-invitation/" + tenant + "/" + event, request.headers().firstValue("Idempotency-Key").orElseThrow());
        assertEquals(request.headers(), provider.request(tenant, event, "recipient@example.invalid", link).headers());
        var payload = json.readTree(body(request));
        assertEquals("school@example.invalid", payload.required("from").asText());
        assertEquals("recipient@example.invalid", payload.required("to").get(0).asText());
        assertTrue(payload.required("text").asText().contains(link.toString()));
    }

    private static byte[] body(HttpRequest request) throws Exception {
        var result = new CompletableFuture<byte[]>();
        var bytes = new ByteArrayOutputStream();
        request.bodyPublisher().orElseThrow().subscribe(new Flow.Subscriber<>() {
            public void onSubscribe(Flow.Subscription subscription) { subscription.request(Long.MAX_VALUE); }

            public void onNext(ByteBuffer item) {
                byte[] chunk = new byte[item.remaining()];
                item.get(chunk);
                bytes.writeBytes(chunk);
            }

            public void onError(Throwable error) { result.completeExceptionally(error); }

            public void onComplete() { result.complete(bytes.toByteArray()); }
        });
        return result.get(5, TimeUnit.SECONDS);
    }
}
