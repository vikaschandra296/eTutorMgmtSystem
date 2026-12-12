package com.etutor.shared.security;

import com.etutor.finance.OfflineCollectionController;
import com.etutor.institution.StaffAccessController;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.util.stream.Stream;
import org.springframework.security.web.util.matcher.RequestMatcher;
import org.springframework.beans.factory.ObjectProvider;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpMethod;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.server.resource.web.BearerTokenAuthenticationEntryPoint;
import org.springframework.http.HttpStatusCode;
import org.springframework.http.MediaType;
import org.springframework.http.ProblemDetail;
import org.springframework.security.web.SecurityFilterChain;
import org.springframework.security.web.servlet.util.matcher.PathPatternRequestMatcher;

@Configuration(proxyBeanMethods = false)
public class ApiSecurityConfiguration {
    public static final String CAPACITY_PATH = "/v1/academic/learning-groups/{groupId}/capacity";

    @Bean
    SecurityFilterChain security(HttpSecurity http, ObjectProvider<JwtDecoder> decoders, org.springframework.core.env.Environment environment, ObjectMapper json) throws Exception {
        JwtDecoder decoder = decoders.getIfAvailable();
        boolean capacityEnabled = decoder != null && environment.matchesProfiles("runtime-db");
        var capacityPatch = PathPatternRequestMatcher.withDefaults().matcher(HttpMethod.PATCH, CAPACITY_PATH);
        var paths = PathPatternRequestMatcher.withDefaults();
        RequestMatcher[] onboarding = Stream.of(
            "/v1/academic/teacher-workspace", "/v1/academic/homework", "/v1/academic/homework/change",
            "/v1/academic/calendar", "/v1/academic/calendar/entry",
            "/v1/academic/exams", "/v1/academic/exams/change", "/v1/academic/timetable", "/v1/academic/timetable/change", "/v1/notifications", "/v1/finance/relief", "/v1/finance/relief/decision",
            "/v1/attendance/register", "/v1/attendance/marks",
            "/v1/students/search", "/v1/students/profile", "/v1/students/profile/update",
            "/v1/platform/tenants", "/v1/platform/tenants/{tenantId}/activation",
            "/v1/platform/tenants/{tenantId}/first-admin-invitation",
            "/v1/institution/admin-invitations", "/v1/institution/admin-invitations/{invitationId}/acceptance",
            "/v1/institution/admin-invitations/{invitationId}/reissue",
            "/v1/institution/branches", StaffAccessController.BRANCH_PATH,
            "/v1/academic/academic-years", "/v1/academic/programs", "/v1/academic/learning-groups",
            "/v1/admissions/applications", "/v1/admissions/applications/{applicationId}/submission",
            "/v1/admissions/applications/{applicationId}/review", "/v1/admissions/applications/{applicationId}/approval",
            "/v1/admissions/applications/{applicationId}/seat-reservation", "/v1/admissions/applications/{applicationId}/enrollment",
            "/v1/admissions/applications/{applicationId}/fee-initialization", OfflineCollectionController.PATH,
            OfflineCollectionController.APPROVAL_PATH, OfflineCollectionController.ALLOCATION_PATH,
            OfflineCollectionController.ALLOCATION_APPROVAL_PATH)
            .map(path -> paths.matcher(HttpMethod.POST, path)).toArray(RequestMatcher[]::new);
        if (capacityEnabled) {
            http.csrf(csrf -> csrf.ignoringRequestMatchers(capacityPatch).ignoringRequestMatchers(onboarding));
        }
        http.sessionManagement(session -> session.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
            .authorizeHttpRequests(auth -> {
                auth.requestMatchers(HttpMethod.GET, "/actuator/health").permitAll();
                if (environment.matchesProfiles("local-docs")) {
                    auth.requestMatchers(HttpMethod.GET, "/swagger-ui.html", "/swagger-ui/**",
                        "/v3/api-docs", "/v3/api-docs/**", "/v3/api-docs.yaml").permitAll();
                }
                if (capacityEnabled) {
                    auth.requestMatchers(HttpMethod.GET, CAPACITY_PATH, OfflineCollectionController.STATEMENT_PATH,
                    auth.requestMatchers(HttpMethod.GET, StaffAccessController.PATH).authenticated();
                        OfflineCollectionController.ALLOCATION_QUEUE_PATH).authenticated();
                    auth.requestMatchers(capacityPatch).authenticated();
                    auth.requestMatchers(onboarding).authenticated();
                }
                auth.anyRequest().denyAll();
            });
        if (decoder != null) {
            var bearer = new BearerTokenAuthenticationEntryPoint();
            http.oauth2ResourceServer(resource -> resource
                .authenticationEntryPoint((request, response, failure) -> {
                    bearer.commence(request, response, failure);
                    response.setContentType(MediaType.APPLICATION_PROBLEM_JSON_VALUE);
                    json.writeValue(response.getOutputStream(),
                        ProblemDetail.forStatusAndDetail(HttpStatusCode.valueOf(response.getStatus()),
                            "Bearer authentication failed."));
                })
                .jwt(jwt -> jwt.decoder(decoder)));
        }
        return http.build();
    }
}
