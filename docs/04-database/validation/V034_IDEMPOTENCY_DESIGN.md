# V034 — Durable idempotency foundation

Status: proposed, implementation and verification pending.

## Ownership and scope
Each service owns its registry in the same PostgreSQL transaction boundary as its business data. The integration schema is the pilot reference, not a remote shared database dependency. Scope keys by tenant, authenticated membership, operation and client key. Authenticate and authorize before claim or replay; derive tenant and actor from trusted server context. SHA-256 fingerprint of canonical validated semantic request, including relevant path parameters and API version. Never store credentials, raw payment card data or unrestricted response payloads.

## Local transaction protocol
INSERT ... ON CONFLICT DO NOTHING claims a key. At READ COMMITTED a subsequent SELECT observes the committed winner. Compare fingerprint before replay; mismatch maps to HTTP 409. Claim, business mutation, safe response reference and outbox commit together. Rollback removes uncommitted claim. At higher isolation retry entire transaction on 40001; bounded retry on 40P01. A committed IN_PROGRESS claim is not a license to rerun an external effect.

## External effects
Commit durable intent before contacting provider. Reuse stable provider key where supported; UNKNOWN outcome requires reconciliation before retry. Provider-specific contracts, lease/fencing and recovery worker are separate implementation gates. No automatic expiration of unresolved claims. Retention must exceed retry and reconciliation windows; preserve permanent business uniqueness. Store resource reference and minimal safe response metadata; replay must reauthorize access.

## Database requirements
Forced tenant RLS, composite membership FK, bounded nonblank operation/key, 32-byte fingerprint, state consistency, immutable identity/fingerprint, terminal completed state. Runtime grants must deny deletion/truncation and unauthorized transitions. Consumer inbox uses tenant/consumer/event identity and atomic local effect plus deduplication record. No claim of exactly-once external delivery.

## Acceptance
Test duplicate keys, distinct tenants/actors/operations, malformed keys/fingerprints, invalid state transitions, completed immutability, restricted RLS, concurrent claims, rollback/retry, payload conflict and replay at service layer. Consumer duplicate delivery and rollback tests. Verify PostgreSQL 16 and 18. Production retention, provider recovery and service authorization remain open.
