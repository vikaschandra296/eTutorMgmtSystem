package com.etutor;

import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.condition.EnabledIfEnvironmentVariable;
import static org.junit.jupiter.api.Assertions.*;

@EnabledIfEnvironmentVariable(named = "ETUTOR_MIGRATION_TEST_URL", matches = ".+")
class FlywayMigrationIT {
    @Test
    void migratesCanonicalBaselineAndValidatesRepeat() {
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
    }
}
