# ADR register
- ADR-001: domain microservices in monorepo; independent ownership, higher operational complexity mitigated by staged deployment.
- ADR-002: shared-schema tenancy with RLS; lower cost than database per tenant, isolation tests mandatory.
- ADR-003: local transactions plus outbox/sagas; eventual consistency explicitly exposed to users.
- ADR-004: OIDC and BFF browser sessions; avoid persistent browser token storage.
- ADR-005: immutable finance ledger and versioned academic publications.
- ADR-006: ECS pilot, defer Kubernetes until scale justifies it.
- ADR-007: Java 21/Spring Boot 3.5 baseline, React/TypeScript; exact supported patch versions and BOM compatibility pending verification.
