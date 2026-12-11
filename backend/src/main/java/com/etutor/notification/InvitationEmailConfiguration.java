package com.etutor.notification;

import com.fasterxml.jackson.databind.ObjectMapper;
import java.net.URI;
import java.net.http.HttpClient;
import java.time.Duration;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Profile;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.scheduling.annotation.EnableScheduling;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

@Configuration(proxyBeanMethods = false)
@Profile("runtime-db")
@ConditionalOnProperty(name = "etutor.invitation-email.enabled", havingValue = "true")
@EnableScheduling
class InvitationEmailConfiguration {
    @Bean
    InvitationEmailRelay invitationEmailRelay(JdbcTemplate jdbc, PlatformTransactionManager manager, ObjectMapper json,
            @Value("${etutor.invitation-email.resend-api-key}") String apiKey,
            @Value("${etutor.invitation-email.sender}") String sender,
            @Value("${etutor.invitation-email.acceptance-url}") URI acceptanceUrl) {
        var client = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(5))
            .followRedirects(HttpClient.Redirect.NEVER).build();
        return new InvitationEmailRelay(jdbc, new TransactionTemplate(manager),
            new ResendInvitationEmailProvider(client, json, apiKey, sender), acceptanceUrl);
    }

    @Bean
    InvitationEmailPoller invitationEmailPoller(InvitationEmailRelay relay) {
        return new InvitationEmailPoller(relay);
    }

    static final class InvitationEmailPoller {
        private static final Logger LOG = LoggerFactory.getLogger(InvitationEmailPoller.class);
        private final InvitationEmailRelay relay;

        InvitationEmailPoller(InvitationEmailRelay relay) {
            this.relay = relay;
        }

        @Scheduled(fixedDelayString = "${etutor.invitation-email.poll-delay-ms:2000}")
        public void poll() {
            try {
                // Bound each batch and yield before polling again.
                for (int i = 0; i < 10 && !Thread.currentThread().isInterrupted(); i++) {
                    if (!relay.deliverOne()) {
                        return;
                    }
                }
            } catch (RuntimeException failure) {
                LOG.warn("Invitation email polling failed ({})", failure.getClass().getSimpleName());
            }
        }
    }
}
