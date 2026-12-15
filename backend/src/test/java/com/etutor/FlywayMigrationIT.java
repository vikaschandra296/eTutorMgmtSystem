package com.etutor;

import org.flywaydb.core.Flyway;
import org.flywaydb.core.api.MigrationVersion;
import org.flywaydb.core.api.exception.FlywayValidateException;
import org.junit.jupiter.api.io.TempDir;
import java.nio.file.Files;
import java.nio.file.Path;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import static org.junit.jupiter.api.Assertions.*;

@EnabledIfEnvironmentVariable(named = "ETUTOR_MIGRATION_TEST_URL", matches = ".+")
class FlywayMigrationIT {
    private static final int EXPECTED_MIGRATIONS = 66;
    private static final MigrationVersion EXPECTED_VERSION = MigrationVersion.fromVersion("66");

    @Test
    void migratesCanonicalBaselineAndValidatesRepeat(@TempDir Path copy) throws Exception {
        var flyway = Flyway.configure()
            .dataSource(System.getenv("ETUTOR_MIGRATION_TEST_URL"),
                System.getenv("ETUTOR_MIGRATION_TEST_USER"),
                System.getenv("ETUTOR_MIGRATION_TEST_PASSWORD"))
            .locations("filesystem:" + System.getenv("ETUTOR_MIGRATION_TEST_LOCATION"))
            .cleanDisabled(true)
            .baselineOnMigrate(false)
            .outOfOrder(false)
            .validateOnMigrate(true)
            .load();
        assertEquals(EXPECTED_MIGRATIONS, flyway.migrate().migrationsExecuted);
        flyway.validate();
        verifyBaseline(flyway);
        assertEquals(0, flyway.migrate().migrationsExecuted);

        // Modify only a disposable copy, never the canonical migration source.
        try (var files = Files.list(Path.of(System.getenv("ETUTOR_MIGRATION_TEST_LOCATION")))) {
            for (Path source : files.filter(Files::isRegularFile).toList()) {
                Files.copy(source, copy.resolve(source.getFileName()));
            }
        }
        Path first = copy.resolve("V001__foundation.sql");
        Files.writeString(first, Files.readString(first) + "\nSELECT 1;\n");
        var modified = Flyway.configure()
            .dataSource(System.getenv("ETUTOR_MIGRATION_TEST_URL"),
                System.getenv("ETUTOR_MIGRATION_TEST_USER"),
                System.getenv("ETUTOR_MIGRATION_TEST_PASSWORD"))
            .locations("filesystem:" + copy.toAbsolutePath())
            .cleanDisabled(true)
            .validateOnMigrate(true)
            .load();
        var failure = assertThrows(FlywayValidateException.class, modified::validate);
        assertTrue(failure.getMessage().contains("checksum mismatch"));
        assertThrows(FlywayValidateException.class, modified::migrate);
        flyway.validate();
        verifyBaseline(flyway);
        verifyHibernateMapping();
        TenantJpaJdbcTransactionProbe.run(
            System.getenv("ETUTOR_MIGRATION_TEST_URL"),
            System.getenv("ETUTOR_MIGRATION_TEST_USER"),
            System.getenv("ETUTOR_MIGRATION_TEST_PASSWORD"));
    }

    private void verifyBaseline(Flyway flyway) {
        var migrations = flyway.info();
        assertEquals(EXPECTED_MIGRATIONS, migrations.applied().length);
        assertEquals(EXPECTED_VERSION, migrations.current().getVersion());
    }

    private void verifyRestrictedRuntime(org.hibernate.SessionFactory factory) {
        // Disposable CI database only. The role cannot own or bypass tenant tables.
        try (var session = factory.openSession()) {
            var tx = session.beginTransaction();
            session.doWork(connection -> {
                try (var statement = connection.createStatement()) {
                    statement.execute("CREATE ROLE etutor_jpa_probe NOLOGIN NOSUPERUSER NOBYPASSRLS");
                    statement.execute("GRANT USAGE ON SCHEMA institution TO etutor_jpa_probe");
                    statement.execute("GRANT SELECT, INSERT ON institution.branch TO etutor_jpa_probe");
                    statement.execute("INSERT INTO platform.tenant(id,slug,display_name,status) VALUES ('a4300000-0000-4000-8000-000000000001','jpa-probe-a','Synthetic A','ACTIVE'),('a4300000-0000-4000-8000-000000000002','jpa-probe-b','Synthetic B','ACTIVE')");
                    statement.execute("SET LOCAL ROLE etutor_jpa_probe");
                }
            });
            var a = java.util.UUID.fromString("a4300000-0000-4000-8000-000000000001");
            var b = java.util.UUID.fromString("a4300000-0000-4000-8000-000000000002");
            var id = java.util.UUID.randomUUID();
            var repository = new com.etutor.institution.persistence.JpaBranchRepository(session);
            assertTrue(repository.findById(a,id).isEmpty());
            session.doWork(connection -> {
                try (var statement = connection.prepareStatement("SELECT set_config('app.tenant_id', ?, true)")) {
                    statement.setString(1,a.toString());
                    statement.execute();
                }
            });
            var branch = new com.etutor.institution.domain.Branch(a,id,"MAIN","Main",com.etutor.institution.domain.Branch.Status.ACTIVE,0);
            assertEquals(branch,repository.insert(branch));
            session.clear();
            assertEquals(branch,repository.findById(a,id).orElseThrow());
            assertTrue(repository.findById(b,id).isEmpty());
            session.doWork(connection -> {
                try (var statement = connection.prepareStatement("SELECT count(*) FROM institution.branch WHERE tenant_id=? AND id=?")) {
                    statement.setObject(1,a);
                    statement.setObject(2,id);
                    try (var rows = statement.executeQuery()) {
                        assertTrue(rows.next());
                        assertEquals(1,rows.getInt(1));
                    }
                }
            });
            tx.rollback();
        }
    }

    private void verifyHibernateMapping() {
        var registry = new org.hibernate.boot.registry.StandardServiceRegistryBuilder()
            .applySetting("hibernate.connection.url", System.getenv("ETUTOR_MIGRATION_TEST_URL"))
            .applySetting("hibernate.connection.username", System.getenv("ETUTOR_MIGRATION_TEST_USER"))
            .applySetting("hibernate.connection.password", System.getenv("ETUTOR_MIGRATION_TEST_PASSWORD"))
            .applySetting("hibernate.hbm2ddl.auto", "validate")
            .applySetting("hibernate.cache.use_second_level_cache", false)
            .applySetting("hibernate.cache.use_query_cache", false)
            .build();
        try {
            try (var factory = new org.hibernate.boot.MetadataSources(registry)
                .addAnnotatedClass(com.etutor.institution.persistence.BranchEntity.class)
                .buildMetadata().buildSessionFactory()) {
                assertTrue(factory.isOpen());
                verifyRestrictedRuntime(factory);

            }
        } finally {
            org.hibernate.boot.registry.StandardServiceRegistryBuilder.destroy(registry);
        }
    }
}
