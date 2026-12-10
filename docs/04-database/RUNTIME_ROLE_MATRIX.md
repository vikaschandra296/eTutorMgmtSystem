# Runtime role matrix (draft)
Based on SECURITY_ARCHITECTURE.md, V001 and V031. Proposed logical roles, not deployed grants.
| Role | Allowed scope | Explicit exclusions |
|---|---|---|
| Migration owner | Schema migration and ownership | Application login |
| Platform service | Tenant registry, subscription and entitlement lifecycle | Other domain writes |
| Identity service | Membership, role and branch grant lifecycle | Finance and health writes |
| Admission service | Admission records and approved seat allocation interface | Direct ledger writes |
| Student service | Student and enrollment lifecycle | Health and finance writes |
| Finance service | Financial commands and scoped reads | IAM administration |
| Audit reader | Authorized audit queries | Audit update/delete |
| Outbox relay | Scoped claim/publish interface | Domain writes |
All runtime roles non-owner, NOSUPERUSER, NOBYPASSRLS, no CREATEROLE/CREATEDB; no inherited owner role. Tenant context is trusted service input, not end-user supplied. Exact grants and command interfaces require domain review. Verify missing context, cross-tenant CRUD, role escalation, PUBLIC grants and pool reuse. Existing synthetic probe roles are not production runtime roles.
