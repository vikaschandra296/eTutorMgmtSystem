package com.etutor;

import com.etutor.institution.domain.Branch;
import com.etutor.academic.LearningGroupCapacityWriter;
import org.springframework.transaction.TransactionDefinition;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import org.springframework.boot.web.context.WebServerApplicationContext;
import org.springframework.context.support.GenericApplicationContext;
import com.etutor.shared.security.JwtAudienceValidator;
import com.nimbusds.jose.JWSAlgorithm;
import com.nimbusds.jose.JWSHeader;
import com.nimbusds.jose.crypto.RSASSASigner;
import com.nimbusds.jwt.JWTClaimsSet;
import com.nimbusds.jwt.SignedJWT;
import java.security.KeyPairGenerator;
import java.security.interfaces.RSAPublicKey;
import java.time.Instant;
import java.util.Date;
import org.springframework.security.oauth2.core.DelegatingOAuth2TokenValidator;
import org.springframework.security.oauth2.jwt.JwtValidators;
import org.springframework.security.oauth2.jwt.NimbusJwtDecoder;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import com.etutor.institution.persistence.JpaBranchRepository;
import com.etutor.shared.persistence.RuntimeRoleSafety;
import com.etutor.shared.persistence.TenantTransactionRunner;
import com.etutor.institution.repository.BranchRepository;
import com.etutor.shared.security.AuthenticatedActor;
import com.etutor.shared.security.VerifiedTenantContext;
import org.springframework.boot.builder.SpringApplicationBuilder;
import com.zaxxer.hikari.HikariConfig;
import com.zaxxer.hikari.HikariDataSource;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import org.springframework.core.io.ClassPathResource;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import java.util.Objects;
import java.util.UUID;
import jakarta.persistence.EntityManagerFactory;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.orm.jpa.EntityManagerFactoryUtils;
import org.springframework.orm.jpa.JpaTransactionManager;
import org.springframework.orm.jpa.LocalContainerEntityManagerFactoryBean;
import org.springframework.orm.jpa.vendor.HibernateJpaVendorAdapter;
import org.springframework.transaction.support.TransactionTemplate;
import static org.junit.jupiter.api.Assertions.*;

/** Disposable CI-only acceptance probe; never run against a production database. */
final class TenantJpaJdbcTransactionProbe {
    private static final String ROLE = "etutor_jpa_tx_probe";

    private static final String ISSUER = "https://issuer.example.invalid";
    private static final String AUDIENCE = "etutor-capacity-test";

    static void run(String url, String migrationUser, String migrationPassword) throws Exception {
        if (!(url.startsWith("jdbc:postgresql://localhost:") ||
              url.startsWith("jdbc:postgresql://127.0.0.1:"))) {
            throw new IllegalArgumentException("Restricted runtime probe requires local disposable PostgreSQL");
        }
        UUID a = UUID.randomUUID(), b = UUID.randomUUID(), branchId = UUID.randomUUID();
        String runtimePassword = UUID.randomUUID().toString();
        try (var admin = DriverManager.getConnection(url, migrationUser, migrationPassword)) {
            try (var sql = admin.createStatement()) {
                sql.execute("CREATE ROLE " + ROLE + " LOGIN PASSWORD '" + runtimePassword
                    + "' NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE");
            }
            String grants = new ClassPathResource("db/access/runtime-api.sql").getContentAsString(StandardCharsets.UTF_8);
            try (var setting = admin.prepareStatement("SELECT set_config('etutor.runtime_role', ?, false)");
                 var sql = admin.createStatement()) {
                assertEquals("22023", assertThrows(SQLException.class, () -> sql.execute(grants)).getSQLState());
                setting.setString(1, migrationUser);
                setting.execute();
                assertEquals("22023", assertThrows(SQLException.class, () -> sql.execute(grants)).getSQLState());
                setting.setString(1, ROLE);
                setting.execute();
                sql.execute("CREATE ROLE etutor_probe_group NOLOGIN");
                sql.execute("GRANT etutor_probe_group TO " + ROLE);
                assertEquals("22023", assertThrows(SQLException.class, () -> sql.execute(grants)).getSQLState());
                sql.execute("REVOKE etutor_probe_group FROM " + ROLE);
            }
            applyRuntimeGrants(admin, false);
            applyRuntimeGrants(admin, false);
            try (var insert = admin.prepareStatement(
                "INSERT INTO platform.tenant(id,slug,display_name,status) VALUES (?,?,?,'ACTIVE')")) {
                insert.setObject(1, a);
                insert.setString(2, "jpatx-" + a.toString().substring(0, 8));
                insert.setString(3, "JPA transaction probe A");
                insert.executeUpdate();
                insert.setObject(1, b);
                insert.setString(2, "jpatx-" + b.toString().substring(0, 8));
                insert.setString(3, "JPA transaction probe B");
                insert.executeUpdate();
            }
            try (var sql = admin.createStatement();
                 var restricted = DriverManager.getConnection(url, ROLE, runtimePassword)) {
                sql.execute("GRANT CREATE ON SCHEMA health TO " + ROLE);
                assertThrows(IllegalStateException.class, () -> RuntimeRoleSafety.requireRestricted(restricted));
                sql.execute("REVOKE CREATE ON SCHEMA health FROM " + ROLE);
                assertDoesNotThrow(() -> RuntimeRoleSafety.requireRestricted(restricted));
                try (var check = restricted.createStatement();
                     var privileges = check.executeQuery("""
                        SELECT has_function_privilege('integration.claim_invitation_email()', 'EXECUTE'),
                               has_any_column_privilege('finance.payment', 'SELECT, INSERT, UPDATE, REFERENCES'),
                               has_any_column_privilege('finance.offline_cash_allocation_request', 'SELECT, INSERT, UPDATE, REFERENCES'),
                               has_any_column_privilege('integration.outbox', 'SELECT, INSERT, UPDATE, REFERENCES'),
                               has_column_privilege('academic.learning_group', 'branch_id', 'UPDATE')
                        """)) {
                    assertTrue(privileges.next());
                    for (int i = 1; i <= 5; i++) {
                        assertFalse(privileges.getBoolean(i), "Unexpected runtime privilege in column " + i);
                    }
                }
            }
            assertThrows(IllegalStateException.class, () -> RuntimeRoleSafety.requireRestricted(admin));
        }

        var config = new HikariConfig();
        config.setJdbcUrl(url);
        config.setUsername(ROLE);
        config.setPassword(runtimePassword);
        config.setMaximumPoolSize(1);
        config.setMinimumIdle(1);
        config.setConnectionTimeout(5000);
        config.setAutoCommit(false);
        config.setPoolName("tenant-jpa-jdbc-acceptance");
        try (var pool = new HikariDataSource(config)) {
            try (var restricted = pool.getConnection()) {
                assertDoesNotThrow(() -> RuntimeRoleSafety.requireRestricted(restricted));
                restricted.rollback();
            }
            var factoryBean = new LocalContainerEntityManagerFactoryBean();
            factoryBean.setDataSource(pool);
            factoryBean.setPackagesToScan("com.etutor.institution.persistence");
            factoryBean.setJpaVendorAdapter(new HibernateJpaVendorAdapter());
            factoryBean.setJpaPropertyMap(Map.of(
                "hibernate.hbm2ddl.auto", "validate",
                "hibernate.cache.use_second_level_cache", "false",
                "hibernate.cache.use_query_cache", "false"));
            factoryBean.afterPropertiesSet();
            try {
                EntityManagerFactory entityManagerFactory = Objects.requireNonNull(factoryBean.getObject());
                var manager = new JpaTransactionManager(entityManagerFactory);
                manager.setDataSource(pool);
                manager.afterPropertiesSet();
                var transactions = new TransactionTemplate(manager);
                var jdbc = new JdbcTemplate(pool);
                int[] backendPid = new int[1];

                transactions.execute(status -> {
                    bind(jdbc, a);
                    var em = Objects.requireNonNull(
                        EntityManagerFactoryUtils.getTransactionalEntityManager(entityManagerFactory));
                    var repository = new JpaBranchRepository(em);
                    var branch = new Branch(a, branchId, "MAIN", "Main", Branch.Status.ACTIVE, 0);
                    assertEquals(branch, repository.insert(branch));
                    assertEquals(1, count(jdbc, a, branchId),
                        "JPA flush must be visible to JDBC in the same transaction");
                    backendPid[0] = jdbc.queryForObject("SELECT pg_backend_pid()", Integer.class);
                    status.setRollbackOnly();
                    return null;
                });

                transactions.execute(status -> {
                    assertEquals(0, jdbc.queryForObject(
                        "SELECT count(*) FROM institution.branch", Integer.class),
                        "A recycled connection must fail closed without tenant context");
                    bind(jdbc, a);
                    assertEquals(0, count(jdbc, a, branchId), "Rolled-back JPA write must disappear");
                    assertEquals(backendPid[0], jdbc.queryForObject("SELECT pg_backend_pid()", Integer.class),
                        "Test must reuse the same physical PostgreSQL connection");
                    return null;
                });

                transactions.execute(status -> {
                    bind(jdbc, b);
                    var em = Objects.requireNonNull(
                        EntityManagerFactoryUtils.getTransactionalEntityManager(entityManagerFactory));
                    var repository = new JpaBranchRepository(em);
                    var branch = new Branch(b, branchId, "OTHER", "Other", Branch.Status.ACTIVE, 0);
                    assertEquals(branch, repository.insert(branch));
                    assertEquals(1, count(jdbc, b, branchId));
                    assertEquals(0, count(jdbc, a, branchId));
                    return null;
                });

                transactions.execute(status -> {
                    bind(jdbc, a);
                    var em = Objects.requireNonNull(
                        EntityManagerFactoryUtils.getTransactionalEntityManager(entityManagerFactory));
                    assertTrue(new JpaBranchRepository(em).findById(b, branchId).isEmpty(),
                        "Tenant A must not retrieve tenant B using its composite key");
                    assertEquals(0, count(jdbc, b, branchId));
                    return null;
                });

                transactions.execute(status -> {
                    assertEquals(0, jdbc.queryForObject(
                        "SELECT count(*) FROM institution.branch", Integer.class));
                    bind(jdbc, b);
                    var em = Objects.requireNonNull(
                        EntityManagerFactoryUtils.getTransactionalEntityManager(entityManagerFactory));
                    assertEquals(b, new JpaBranchRepository(em).findById(b, branchId)
                        .orElseThrow().tenantId());
                    assertEquals(1, count(jdbc, b, branchId));
                    assertEquals(backendPid[0], jdbc.queryForObject("SELECT pg_backend_pid()", Integer.class));
                    return null;
                });
            } finally {
                factoryBean.destroy();
            }
        }
        seedCapacityRead(url, migrationUser, migrationPassword, b, branchId);
        var keys = KeyPairGenerator.getInstance("RSA");
        keys.initialize(2048);
        var trusted = keys.generateKeyPair();
        var untrusted = keys.generateKeyPair();
        var decoder = NimbusJwtDecoder.withPublicKey((RSAPublicKey) trusted.getPublic()).build();
        decoder.setJwtValidator(new DelegatingOAuth2TokenValidator<>(
            JwtValidators.createDefaultWithIssuer(ISSUER), new JwtAudienceValidator(AUDIENCE)));
        // Verify actual application wiring, not only a manually constructed JPA manager.
        try (var context = new SpringApplicationBuilder(EtutorApplication.class)
                .profiles("runtime-db")
                .initializers(application -> ((GenericApplicationContext) application)
                    .registerBean(JwtDecoder.class, () -> decoder))
                .properties("server.port=0",
                    "ETUTOR_RUNTIME_DB_URL=" + url,
                    "ETUTOR_RUNTIME_DB_USER=" + ROLE,
                    "ETUTOR_RUNTIME_DB_PASSWORD=" + runtimePassword,
                    "ETUTOR_RUNTIME_DB_MAX_POOL=2")
                .run()) {
            verifyCapacityRead((WebServerApplicationContext) context, branchId,
                token(new RSASSASigner(trusted.getPrivate()), b, AUDIENCE),
                token(new RSASSASigner(trusted.getPrivate()), a, AUDIENCE),
                token(new RSASSASigner(untrusted.getPrivate()), b, AUDIENCE),
                token(new RSASSASigner(trusted.getPrivate()), b, "other-api"));
            var writer = context.getBean(LearningGroupCapacityWriter.class);
            var writeTransaction = new TransactionTemplate(context.getBean(JpaTransactionManager.class));
            writeTransaction.setIsolationLevel(TransactionDefinition.ISOLATION_REPEATABLE_READ);
            var jdbc = context.getBean(JdbcTemplate.class);
            var wrongTransaction = assertThrows(org.springframework.dao.InvalidDataAccessApiUsageException.class,
                () -> writer.compareAndSet(b, branchId, 12, 0, 13));
            assertInstanceOf(IllegalStateException.class, wrongTransaction.getCause());
            var updated = writeTransaction.execute(status -> {
                bind(jdbc, b);
                return writer.compareAndSet(b, branchId, 12, 0, 13).orElseThrow();
            });
            assertEquals(13, updated.capacity());
            assertEquals(1, updated.revision());
            writeTransaction.executeWithoutResult(status -> {
                bind(jdbc, b);
                assertTrue(writer.compareAndSet(b, branchId, 13, 0, 14).isEmpty(), "Stale revision");
                assertTrue(writer.compareAndSet(b, branchId, 12, 1, 14).isEmpty(), "Stale capacity");
                assertEquals(2, writer.compareAndSet(b, branchId, 13, 1, 14).orElseThrow().revision());
                status.setRollbackOnly();
            });
            writeTransaction.executeWithoutResult(status -> {
                bind(jdbc, b);
                assertEquals(2, writer.compareAndSet(b, branchId, 13, 1, 15).orElseThrow().revision(),
                    "Rollback must restore both capacity and revision");
                status.setRollbackOnly();
            });
            var patchBase = "http://localhost:" + ((WebServerApplicationContext) context).getWebServer().getPort()
                + "/v1/academic/learning-groups/";
            CapacityPatchProbe.run(url, migrationUser, migrationPassword, b, branchId, patchBase,
                token(new RSASSASigner(trusted.getPrivate()), b, AUDIENCE),
                token(new RSASSASigner(trusted.getPrivate()), a, AUDIENCE));
            OnboardingProbe.run(url, migrationUser, migrationPassword, ROLE, b, branchId, patchBase,
                token(new RSASSASigner(trusted.getPrivate()), b, AUDIENCE),
                token(new RSASSASigner(trusted.getPrivate()), a, AUDIENCE),
                invitationToken(new RSASSASigner(trusted.getPrivate()), b, "admin@example.invalid"),
                invitationToken(new RSASSASigner(trusted.getPrivate()), b, "different@example.invalid"),
                invitationToken(new RSASSASigner(trusted.getPrivate()), a, "admin@example.invalid"),
                new RSASSASigner(trusted.getPrivate()));
            try (var admin = DriverManager.getConnection(url, migrationUser, migrationPassword)) {
                applyRuntimeGrants(admin, true);
            }
            InvitationEmailRelayProbe.verify(url, migrationUser, migrationPassword, b,
                context.getBean(JdbcTemplate.class), context.getBean(JpaTransactionManager.class));
            var runner = context.getBean(TenantTransactionRunner.class);
            var repository = context.getBean(BranchRepository.class);
            var tenantA = new VerifiedTenantContext(a, UUID.randomUUID(),
                new AuthenticatedActor("https://issuer.example.invalid", "jpa-probe"));
            var tenantB = new VerifiedTenantContext(b, UUID.randomUUID(),
                new AuthenticatedActor("https://issuer.example.invalid", "jpa-probe"));
            runner.execute(tenantA, () -> {
                assertTrue(repository.findById(b, branchId).isEmpty());
                assertThrows(IllegalStateException.class,
                    () -> runner.execute(tenantB, () -> "nested"));
                return null;
            });
            runner.execute(tenantB, () -> {
                assertEquals(b, repository.findById(b, branchId).orElseThrow().tenantId());
                return null;
            });
        }
    }

    private static void applyRuntimeGrants(Connection admin, boolean relay) throws Exception {
        String grants = new ClassPathResource("db/access/runtime-api.sql").getContentAsString(StandardCharsets.UTF_8);
        try (var settings = admin.prepareStatement("""
            SELECT set_config('etutor.runtime_role', ?, false), set_config('etutor.invitation_relay', ?, false)
            """); var sql = admin.createStatement()) {
            settings.setString(1, ROLE);
            settings.setString(2, Boolean.toString(relay));
            settings.execute();
            sql.execute(grants);
            assertNull(sql.getWarnings(), "Grant application should complete without database warnings");
        }
    }

    private static void seedCapacityRead(String url, String user, String password,
            UUID tenant, UUID branch) throws Exception {
        var jdbc = new JdbcTemplate(new org.springframework.jdbc.datasource.DriverManagerDataSource(url, user, password));
        UUID year = UUID.randomUUID(), program = UUID.randomUUID();
        UUID membership = UUID.randomUUID(), role = UUID.randomUUID();
        UUID otherBranch = UUID.randomUUID();
        jdbc.update("INSERT INTO academic.academic_year VALUES (?, ?, 'PROBE', DATE '2026-01-01', DATE '2026-12-31', 'ACTIVE')",
            tenant, year);
        jdbc.update("INSERT INTO academic.program VALUES (?, ?, 'PROBE', 'Capacity probe', 'SCHOOL')", tenant, program);
        jdbc.update("INSERT INTO academic.learning_group (tenant_id,id,branch_id,year_id,program_id,code,capacity) VALUES (?,?,?,?,?,'PROBE',12)",
            tenant, branch, branch, year, program);
        jdbc.update("INSERT INTO institution.branch (tenant_id,id,code,name,status) VALUES (?,?,'CAP_PROBE','Other branch','ACTIVE')",
            tenant, otherBranch);
        jdbc.update("INSERT INTO academic.learning_group (tenant_id,id,branch_id,year_id,program_id,code,capacity) VALUES (?,?,?,?,?,'PRIVATE',5)",
            tenant, new UUID(0, 42), otherBranch, year, program);
        jdbc.update("INSERT INTO iam.membership (tenant_id,id,issuer,subject,status) VALUES (?,?,'https://issuer.example.invalid','capacity-probe','ACTIVE')",
            tenant, membership);
        jdbc.update("INSERT INTO iam.role VALUES (?,?,'CAPACITY_PROBE')", tenant, role);
        jdbc.update("INSERT INTO iam.membership_role VALUES (?,?,?)", tenant, membership, role);
        jdbc.update("INSERT INTO iam.role_permission VALUES (?,?,'academic.capacity.manage')", tenant, role);
        jdbc.update("INSERT INTO iam.branch_grant VALUES (?,?,?)", tenant, membership, branch);
    }

    private static void verifyCapacityRead(WebServerApplicationContext context, UUID group,
            String tenant, String otherTenant, String invalidSignature, String wrongAudience) throws Exception {
        var root = "http://localhost:" + context.getWebServer().getPort() + "/v1/academic/learning-groups/";
        var uri = URI.create(root + group + "/capacity");
        try (var client = HttpClient.newHttpClient()) {
            var response = readCapacity(client, uri, tenant);
            assertEquals(200, response.statusCode(), response.body());
            assertEquals("no-store", response.headers().firstValue("Cache-Control").orElseThrow());
            var body = new ObjectMapper().readTree(response.body());
            assertEquals(group.toString(), body.required("id").asText());
            assertEquals(12, body.required("capacity").intValue());
            assertEquals(0L, body.required("revision").longValue());
            assertEquals(403, readCapacity(client, uri, otherTenant).statusCode());
            assertEquals(404, readCapacity(client, URI.create(root + new UUID(0, 42) + "/capacity"), tenant).statusCode());
            assertEquals(404, readCapacity(client, URI.create(root + UUID.randomUUID() + "/capacity"), tenant).statusCode());
            assertEquals(400, readCapacity(client, URI.create(root + "invalid/capacity"), tenant).statusCode());
            assertEquals(401, readCapacity(client, uri, invalidSignature).statusCode());
            assertEquals(401, readCapacity(client, uri, wrongAudience).statusCode());
            var anonymous = client.send(HttpRequest.newBuilder(uri).build(), HttpResponse.BodyHandlers.ofString());
            assertEquals(401, anonymous.statusCode());
            assertTrue(anonymous.headers().firstValue("Content-Type").orElseThrow().startsWith("application/problem+json"));
        }
    }

    private static HttpResponse<String> readCapacity(HttpClient client, URI uri, String tenant) throws Exception {
        return client.send(HttpRequest.newBuilder(uri).header("Authorization", "Bearer " + tenant).build(),
            HttpResponse.BodyHandlers.ofString());
    }

    private static String token(RSASSASigner signer, UUID tenant, String audience) throws Exception {
        return signedActor(signer, tenant, audience, "capacity-probe");
    }

    static String checkerToken(RSASSASigner signer, UUID tenant) throws Exception {
        return signedActor(signer, tenant, AUDIENCE, "cash-checker");
    }

    private static String signedActor(RSASSASigner signer, UUID tenant, String audience, String subject) throws Exception {
        var claims = new JWTClaimsSet.Builder().issuer(ISSUER).audience(audience)
            .subject(subject).claim("tenant_id", tenant.toString())
            .expirationTime(Date.from(Instant.now().plusSeconds(300))).build();
        var jwt = new SignedJWT(new JWSHeader(JWSAlgorithm.RS256), claims);
        jwt.sign(signer);
        return jwt.serialize();
    }

    static String invitationToken(RSASSASigner signer, UUID tenant, String email) throws Exception {
        var claims = new JWTClaimsSet.Builder().issuer(ISSUER).audience(AUDIENCE)
            .subject("invited-administrator").claim("tenant_id", tenant.toString())
            .claim("email", email).claim("email_verified", true)
            .expirationTime(Date.from(Instant.now().plusSeconds(300))).build();
        var jwt = new SignedJWT(new JWSHeader(JWSAlgorithm.RS256), claims);
        jwt.sign(signer);
        return jwt.serialize();
    }

    private static void bind(JdbcTemplate jdbc, UUID tenant) {
        assertEquals(tenant.toString(), jdbc.queryForObject(
            "SELECT set_config('app.tenant_id', ?, true)", String.class, tenant.toString()));
    }

    private static int count(JdbcTemplate jdbc, UUID tenant, UUID branchId) {
        return jdbc.queryForObject(
            "SELECT count(*) FROM institution.branch WHERE tenant_id=? AND id=?",
            Integer.class, tenant, branchId);
    }
}
