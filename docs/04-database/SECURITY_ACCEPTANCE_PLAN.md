# Security acceptance plan
Derived from docs/03-architecture/SECURITY_ARCHITECTURE.md. Status: planned, not certified.

| Gate | Evidence required |
|---|---|
| Runtime roles | Non-owner, NOBYPASSRLS, no DDL or role escalation; service-specific grants tested |
| Tenant context | Verified membership, transaction-local context, pool reuse and missing context tests |
| Resource authorization | Branch and guardian relationship checks; IDOR and revoked membership tests |
| Sensitive data | Health/student access audit, log redaction, private files and retention review |
| Identity | JWT validation, privileged MFA, BFF cookie and CSRF tests |
| Supply chain | SBOM, pinned dependencies, secret and vulnerability scans |

Database RLS probes are not proof of API authorization. A runtime role able to set tenant context must be controlled by trusted service code. Release blocks on unresolved critical security findings. Next: inventory IAM tables and grants; define runtime-role matrix before changing schema. API-dependent tests remain pending implementation.

## Verified IAM probe evidence
Run 48506171778 (commit 708cea7bcfb7407fc4c67247b37f3983a6e2f8a1): PG16 and PG18 passed missing context, tenant A/B membership isolation, denied membership writes and forbidden platform/finance access. Synthetic restricted role only; production service grants, authenticated tenant binding and pool reuse remain open.
