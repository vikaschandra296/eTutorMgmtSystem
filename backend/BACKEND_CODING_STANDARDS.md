# Backend coding standards

Mandatory for new and changed backend code.

- Organize by business feature with controller, dto, service, domain, repository and mapper boundaries as needed. Shared infrastructure belongs in shared packages.
- Never accept or return persistence entities at HTTP boundaries. Separate request and response DTOs; explicitly allowlist fields through mapping. Never bind tenant, audit, status or version fields from arbitrary client input.
- Controllers handle HTTP mapping, validated DTOs and delegation only. No SQL, transaction orchestration or business rules.
- Use constructor injection; no field injection. Prefer explicit constructors over unnecessary dependencies.
- Use Jakarta Bean Validation and reusable constraints. Match OpenAPI and PostgreSQL Unicode length, whitespace and normalization semantics; test boundary cases.
- Authenticate through Spring Security. Services independently verify active membership, tenant, permissions and branch scope. Never trust tenant headers alone. Keep endpoints denied until complete security wiring is verified.
- Application services own transactions and idempotency; repositories use parameterized queries. Bind tenant context transaction-locally with restricted nonowner roles and test connection reuse.
- Use explicit domain/DTO mapping; avoid reflection-based mass assignment. Do not log credentials, tokens or personal data.
- Centralize sanitized RFC 9457 ProblemDetail errors, including security filter errors; do not expose SQL or stack traces.
- Test DTO constraints, HTTP validation, authentication, authorization, idempotency, rollback, cross-tenant access and persistence. Unit tests alone do not certify an endpoint.
- Require review and applicable CI before integration. Add automated architecture checks to prevent entity exposure and controller-to-repository dependencies.
- Use supported pinned dependencies, dependency scanning and reproducible builds.

Current baseline: DTOs, reusable key validation and thin branch controller committed. Runtime security, service implementation, mapper, persistence, common error handling and architecture enforcement remain pending.
