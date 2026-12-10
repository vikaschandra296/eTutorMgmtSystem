package com.etutor;

import com.etutor.institution.domain.Branch;
import com.etutor.institution.persistence.JpaBranchRepository;
import com.etutor.shared.persistence.RuntimeRoleSafety;
import com.etutor.shared.persistence.TenantTransactionRunner;
import com.etutor.institution.repository.BranchRepository;
import com.etutor.shared.security.AuthenticatedActor;
import com.etutor.shared.security.VerifiedTenantContext;
import org.springframework.boot.builder.SpringApplicationBuilder;
import com.zaxxer.hikari.HikariConfig;
import com.zaxxer.hikari.HikariDataSource;
import java.sql.DriverManager;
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
                sql.execute("GRANT USAGE ON SCHEMA institution TO " + ROLE);
                sql.execute("GRANT SELECT, INSERT ON institution.branch TO " + ROLE);
            }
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
        // Verify actual application wiring, not only a manually constructed JPA manager.
        try (var context = new SpringApplicationBuilder(EtutorApplication.class)
                .profiles("runtime-db")
                .properties("server.port=0",
                    "ETUTOR_RUNTIME_DB_URL=" + url,
                    "ETUTOR_RUNTIME_DB_USER=" + ROLE,
                    "ETUTOR_RUNTIME_DB_PASSWORD=" + runtimePassword,
                    "ETUTOR_RUNTIME_DB_MAX_POOL=1")
                .run()) {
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
