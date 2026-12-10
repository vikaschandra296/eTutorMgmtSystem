package com.etutor;

import org.flywaydb.core.Flyway;
import org.flywaydb.core.api.exception.FlywayValidateException;
import org.junit.jupiter.api.io.TempDir;
import java.nio.file.Files;
import java.nio.file.Path;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import static org.junit.jupiter.api.Assertions.*;

@EnabledIfEnvironmentVariable(named = "ETUTOR_MIGRATION_TEST_URL", matches = ".+")
class FlywayMigrationIT {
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
        assertEquals(41, flyway.migrate().migrationsExecuted);
        flyway.validate();
        assertEquals(41, flyway.info().applied().length);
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
        assertEquals(41, flyway.info().applied().length);
    }
}
