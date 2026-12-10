package com.etutor.shared.persistence;

import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import static org.junit.jupiter.api.Assertions.*;

class RuntimeDatabaseConfigurationTest {
    @ParameterizedTest
    @ValueSource(strings = {"localhost:5432/db", "127.0.0.1/db",
        "remote/db?sslmode=verify-full", "localhost:5432,remote/db?sslmode=verify-full"})
    void acceptsSupportedConnections(String location) {
        assertDoesNotThrow(() -> RuntimeDatabaseConfiguration.validateJdbcUrl("jdbc:postgresql://" + location));
    }

    @ParameterizedTest
    @ValueSource(strings = {"remote/db", "localhost:5432,remote/db",
        "remote/db?ApplicationName=sslmode=verify-full", "remote/db?sslmode=verify-full&sslmode=disable",
        "remote/db?sslmode=verify-full&sslfactory=custom", "localhost/db?user=override"})
    void rejectsUnsafeConfiguration(String location) {
        assertThrows(IllegalArgumentException.class,
            () -> RuntimeDatabaseConfiguration.validateJdbcUrl("jdbc:postgresql://" + location));
    }
}
