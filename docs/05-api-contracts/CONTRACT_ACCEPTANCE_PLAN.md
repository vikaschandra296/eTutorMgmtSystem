# API contract acceptance plan
Status: preliminary, pending product requirements reconciliation. Follow docs/03-architecture/SERVICE_BOUNDARIES.md and SECURITY_ARCHITECTURE.md.

First vertical slice: platform tenant provisioning and subscription, identity membership, institution branch setup, academic capacity, admission application and enrollment, finance fee demand/payment/receipt. Service ownership remains with the respective domains; no direct cross-service table access.

Contract requirements: OpenAPI 3.1, explicit request/response schemas, stable IDs, versioning, consistent problem responses, pagination, idempotency for retried mutations, verified tenant membership and branch authorization, correlation IDs, no sensitive data in errors. Specify conflict and retry semantics for admission capacity and financial transactions. Define asynchronous events against existing EVENT_CATALOG.md before finalizing contracts.

Acceptance: lint and schema validation, consumer/provider contract tests, negative authorization tests, concurrency and idempotency tests. Drafts may proceed against the pinned database baseline; final contracts require requirement and domain review. The capacity GET and PATCH endpoints have provider coverage in the PostgreSQL 16 and 18 Flyway integration workflow. The six onboarding and setup POST operations have HTTP provider coverage in the same workflow, including response shape, signed JWT authorization, replay and documented conflicts. Invitation delivery and acceptance require a separate workflow.
