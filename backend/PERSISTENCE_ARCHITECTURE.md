# Persistence and consistency policy

JPA/Hibernate is the default for standard domain persistence. Use Spring JDBC for explicit SQL, financial invariants, bulk operations and PostgreSQL-specific locking where justified. Neither technology determines consistency. Use synchronous authoritative outcomes where required; asynchronous outbox processing only where delayed visibility is acceptable. Financial integrity, tenant isolation and authorization are never relaxed.

Flyway owns schema changes, using the canonical versioned SQL migration directory and separate privileged deployment credentials. Hibernate validates mappings; no automatic DDL, open-session-in-view or shared entity/query cache. Do not baseline existing databases automatically.

JPA and JDBC must share one datasource and transaction manager for atomic mixed operations. Bind verified tenant context transaction-locally before tenant SQL; do not reuse an EntityManager across tenants. Test same physical connection, rollback, flush ordering, tenant isolation and restricted role permissions on PostgreSQL 16 and 18. Do not expose entities in REST responses.

Runtime persistence remains disabled until datasource, migration validation, mappings and authorization are verified. External calls must not hold database locks; use transactional outbox and idempotent consumers.
