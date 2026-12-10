package com.etutor.shared.persistence;

import com.etutor.institution.persistence.JpaBranchRepository;
import com.etutor.institution.repository.BranchRepository;
import com.zaxxer.hikari.HikariConfig;
import com.zaxxer.hikari.HikariDataSource;
import jakarta.persistence.EntityManagerFactory;
import java.sql.SQLException;
import java.util.Arrays;
import java.util.HashSet;
import java.util.Set;
import org.postgresql.Driver;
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
        validateJdbcUrl(url);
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

    static void validateJdbcUrl(String url) {
        if (!url.startsWith("jdbc:postgresql://")) {
            throw new IllegalArgumentException("Expected a PostgreSQL network URL");
        }
        int query = url.indexOf('?');
        if (query >= 0) {
            var seen = new HashSet<String>();
            for (String parameter : url.substring(query + 1).split("&", -1)) {
                String key = parameter.split("=", 2)[0];
                if (!ALLOWED_PARAMETERS.contains(key) || !seen.add(key)) {
                    throw new IllegalArgumentException("Unsupported or duplicate runtime JDBC parameter");
                }
            }
        }
        var properties = Driver.parseURL(url, null);
        if (properties == null) {
            throw new IllegalArgumentException("Invalid PostgreSQL URL");
        }
        boolean local = Arrays.stream(properties.getProperty("PGHOST").split(",", -1))
            .allMatch(host -> host.equalsIgnoreCase("localhost") || host.equals("127.0.0.1")
                || host.equals("[::1]"));
        if (!local && !"verify-full".equals(properties.getProperty("sslmode"))) {
            throw new IllegalArgumentException("Remote database connections require verified TLS");
        }
    }

    private static final Set<String> ALLOWED_PARAMETERS = Set.of(
        "sslmode", "sslrootcert", "sslcert", "sslkey", "ApplicationName", "connectTimeout",
        "socketTimeout", "tcpKeepAlive", "targetServerType", "loadBalanceHosts");

    @Bean
    BranchRepository branchRepository(EntityManagerFactory factory) {
        return new JpaBranchRepository(SharedEntityManagerCreator.createSharedEntityManager(factory));
    }
}
