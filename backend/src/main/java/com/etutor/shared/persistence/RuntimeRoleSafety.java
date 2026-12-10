package com.etutor.shared.persistence;

import java.sql.Connection;
import java.sql.SQLException;
import java.util.Objects;

/**
 * Fails closed when a runtime connection can perform privileged schema operations
 * or act as the owner of a tenant-scoped table.
 * This is a defense-in-depth guard; exact service grants require separate review.
 */
public final class RuntimeRoleSafety {
    private RuntimeRoleSafety() {}

    public static void requireRestricted(Connection connection) throws SQLException {
        Objects.requireNonNull(connection);
        String sql = """
            SELECT r.rolsuper, r.rolbypassrls, r.rolcreatedb, r.rolcreaterole,
                   has_database_privilege(current_user, current_database(), 'CREATE'),
                   EXISTS (
                     SELECT 1 FROM pg_namespace n
                     WHERE n.nspname IN ('platform','institution','iam','academic',
                       'admission','student','finance','hr','integration')
                       AND has_schema_privilege(current_user, n.oid, 'CREATE')
                   ),
                   EXISTS (
                     SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
                     WHERE n.nspname IN ('platform','institution','iam','academic',
                       'admission','student','finance','hr','integration')
                       AND c.relkind IN ('r','p')
                       AND pg_has_role(current_user, c.relowner, 'MEMBER')
                   )
            FROM pg_roles r WHERE r.rolname=current_user
            """;
        try (var statement = connection.prepareStatement(sql);
             var rows = statement.executeQuery()) {
            if (!rows.next()) {
                throw new IllegalStateException("Runtime database role could not be verified");
            }
            for (int i = 1; i <= 7; i++) {
                if (rows.getBoolean(i)) {
                    throw new IllegalStateException("Runtime database role has unsafe privileges");
                }
            }
        }
    }
}
