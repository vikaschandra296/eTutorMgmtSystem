package com.etutor.shared.persistence;

import com.etutor.institution.persistence.JpaBranchRepository;
import com.etutor.institution.repository.BranchRepository;
import com.zaxxer.hikari.HikariConfig;
import com.zaxxer.hikari.HikariDataSource;
import jakarta.persistence.EntityManagerFactory;
import java.sql.SQLException;
import java.util.Locale;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Profile;
import org.springframework.orm.jpa.SharedEntityManagerCreator;

/**
 * Explicitly gated runtime persistence: never enabled by the default profile.
 * Schema changes are performed separately by privileged deployment migrations.
 */
@Configuration(proxyBeanMethods = false)
@Profile("runtime-db")
public class RuntimeDatabaseConfiguration {
    @Bean(destroyMethod = "close")
    HikariDataSource runtimeDataSource(
        @Value("${ETUTOR_RUNTIME_DB_URL}") String url,
        @Value("${ETUTOR_RUNTIME_DB_USER}") String username,
        @Value("${ETUTOR_RUNTIME_DB_PASSWORD}") String password,
        @Value("${ETUTOR_RUNTIME_DB_MAX_POOL:10}") int maximumPoolSize) {
        if (!url.startsWith("jdbc:postgresql://") || username.isBlank() ||
                password.isBlank() || maximumPoolSize < 1 || maximumPoolSize > 32) {
            throw new IllegalArgumentException("Unsafe runtime datasource configuration");
        }
        var lowerUrl = url.toLowerCase(Locale.ROOT);
        boolean local = lowerUrl.startsWith("jdbc:postgresql://localhost:") ||
            lowerUrl.startsWith("jdbc:postgresql://127.0.0.1:");
        if (!local && !lowerUrl.contains("sslmode=verify-full")) {
            throw new IllegalArgumentException("Remote database connections require verified TLS");
        }
        if (lowerUrl.contains("password=") || lowerUrl.contains("user=")) {
            throw new IllegalArgumentException("Database credentials must not be embedded in JDBC URL");
        }
        var config = new HikariConfig();
        config.setJdbcUrl(url);
        config.setUsername(username);
        config.setPassword(password);
        config.setAutoCommit(false);
        config.setMaximumPoolSize(maximumPoolSize);
        config.setMinimumIdle(0);
        config.setConnectionTimeout(10000);
        config.setPoolName("etutor-runtime");
        var pool = new HikariDataSource(config);
        try (var connection = pool.getConnection()) {
            RuntimeRoleSafety.requireRestricted(connection);
            connection.rollback();
        } catch (SQLException | RuntimeException error) {
            pool.close();
            throw new IllegalStateException("Runtime datasource privilege validation failed", error);
        }
        return pool;
    }

    @Bean
    BranchRepository branchRepository(EntityManagerFactory factory) {
        return new JpaBranchRepository(SharedEntityManagerCreator.createSharedEntityManager(factory));
    }
}
