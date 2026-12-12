package com.etutor.student;

import com.etutor.onboarding.OnboardingWrites;
import com.etutor.shared.persistence.TenantTransactionRunner;
import com.etutor.shared.security.AuthenticatedActorResolver;
import com.etutor.shared.validation.ValidIdempotencyKey;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.SQLException;
import java.util.List;
import java.util.UUID;
import org.springframework.context.annotation.Profile;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@Profile("runtime-db")
@RequestMapping("/v1/students")
public class StudentProfileController {
    private final JdbcTemplate jdbc;
    private final TenantTransactionRunner transactions;
    private final AuthenticatedActorResolver actors;
    private final OnboardingWrites writes;
    private final ObjectMapper mapper;

    public StudentProfileController(JdbcTemplate jdbc, TenantTransactionRunner transactions,
            AuthenticatedActorResolver actors, OnboardingWrites writes, ObjectMapper mapper) {
        this.jdbc = jdbc;
        this.transactions = transactions;
        this.actors = actors;
        this.writes = writes;
        this.mapper = mapper;
    }

    public record Page(List<JsonNode> items, String nextStudentId) {}
    public record Saved(UUID studentId, long revision) {}

    @PostMapping("/search")
    public ResponseEntity<Page> search(Authentication auth, @RequestBody JsonNode body) {
        String query = field(body, "query", 200);
        if (query.isBlank()) throw invalid();
        UUID after = body.has("afterStudentId") ? id(body, "afterStudentId") : null;
        var rows = find(auth, id(body, "branchId"), query, after, null);
        String next = rows.size() > 20 ? rows.get(19).required("studentId").asText() : null;
        return ResponseEntity.ok().cacheControl(CacheControl.noStore())
            .body(new Page(rows.subList(0, Math.min(20, rows.size())), next));
    }

    @PostMapping("/profile")
    public ResponseEntity<JsonNode> profile(Authentication auth, @RequestBody JsonNode body) {
        var rows = find(auth, id(body, "branchId"), null, null, id(body, "studentId"));
        if (rows.isEmpty()) throw unavailable();
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(rows.get(0));
    }

    private List<JsonNode> find(Authentication auth, UUID branch, String query, UUID after, UUID student) {
        var actor = actors.resolve(auth);
        try {
            return transactions.executeAuthorizedRead(actors.tenantId(auth), () -> jdbc.query(
                "SELECT value::text FROM jsonb_array_elements(student.find_profiles(?,?,?,?,?,?))",
                (rs, n) -> {
                    try {
                        return mapper.readTree(rs.getString(1));
                    } catch (java.io.IOException error) {
                        throw new IllegalStateException("Invalid profile data", error);
                    }
                }, actor.issuer(), actor.subject(), branch, query, after, student));
        } catch (RuntimeException error) {
            for (Throwable cause = error; cause != null; cause = cause.getCause()) {
                if (cause instanceof SQLException sql) {
                    if ("23503".equals(sql.getSQLState())) throw unavailable();
                    if ("42501".equals(sql.getSQLState())) {
                        throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Enrollment permission required.");
                    }
                }
            }
            throw error;
        }
    }

    @PostMapping("/profile/update")
    public ResponseEntity<Saved> update(Authentication auth, @RequestBody JsonNode body,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key) {
        UUID branch = id(body, "branchId");
        UUID student = id(body, "studentId");
        var revision = body.path("revision");
        String name = field(body, "preferredName", 100);
        String guardian = field(body, "guardianName", 150);
        String phone = field(body, "guardianPhone", 16);
        if (body.size() != 6 || !revision.isIntegralNumber() || !revision.canConvertToLong()
                || revision.longValue() < 0 || !phone.matches("([+]?[0-9]{7,15})?")) throw invalid();
        var saved = writes.updateStudentProfile(auth, key, branch,
            List.of(branch, student, revision.longValue(), name, guardian, phone), Saved.class,
            (tenant, member) -> new Saved(student, jdbc.queryForObject(
                "SELECT student.save_profile(?,?,?,?,?,?,?)", Long.class, member, branch, student,
                revision.longValue(), name, guardian, phone)), Saved::studentId);
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(saved);
    }

    private static String field(JsonNode body, String key, int max) {
        String value = body.path(key).textValue();
        if (value == null || value.length() > max || value.chars().anyMatch(Character::isISOControl)) throw invalid();
        return value.strip();
    }

    private static UUID id(JsonNode body, String key) {
        String value = field(body, key, 36);
        try {
            UUID result = UUID.fromString(value);
            if (result.toString().equalsIgnoreCase(value)) return result;
        } catch (IllegalArgumentException malformed) {
            throw invalid();
        }
        throw invalid();
    }

    private static ResponseStatusException invalid() {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, "Check the student details and try again.");
    }

    private static ResponseStatusException unavailable() {
        return new ResponseStatusException(HttpStatus.NOT_FOUND, "Student or branch unavailable.");
    }
}
