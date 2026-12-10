# Product readiness and database exit gates

Status: proposed working acceptance framework; not a release certification.
Goal: a commercially deployable multi-tenant education management product, not a demonstration.

## Verified database evidence
- Workflow 48491575354, commit d8ead140272f7782d79aa6741b6266e4db2ba499: PostgreSQL 16 and 18 passed 41 migrations, exact DB-T313–900 inventory (588), and 11 Java tests per version.
- Extended fixture: 9 tenants, 90,000 accounts; PG16 1335.766 s, PG18 666.277 s. These are fixture timings, not customer API SLOs.
- V041 restores V038 validation structure after mixed V040 results. Freeze speculative tuning unless a defined workload misses its acceptance target.

## Database exit gates
| Gate | Status | Required evidence |
|---|---|---|
| Fresh migrations and regression | Verified in extended CI | Maintain both versions and audit other workflows |
| Historical DB-T001–312 | Open | Recover originals or document traceability and risk-based replacement without claiming original execution |
| Backup and restore | Logical recovery verified; production DR open | Run 48498542204 passed independent cluster restore, schema/data comparison and financial/RLS assertions on PG16/18; PITR, retention and production recovery targets remain open |
| Upgrade readiness | Open | Representative populated database upgrade, rollback/recovery rehearsal |
| Endurance | Open | Defined workload, sustained concurrency, latency, errors, resource use and invariants |
| Security | Open | Least privilege, secrets, tenant isolation, operational access review |

## Product release gates
| Gate | Evidence required before commercial release |
|---|---|
| Customer value | Validated target segment, pilot feedback, prioritized workflows |
| Vertical delivery | Institution onboarding through student admission, fees and receipts; API, UI and tests |
| Security/privacy | Threat model, access controls, privacy obligations, vulnerability remediation |
| Reliability | Measured service SLOs, restore drills, monitoring, incident runbooks |
| Commercial operations | Subscription/entitlement model, billing, onboarding, support and terms |
| Release | Staging acceptance, pilot signoff, deployment and rollback rehearsal |

Proposed targets pending workload and stakeholder approval: 99.9% availability, standard API P95 under 300 ms, RPO <=15 min, RTO <=60 min. Zero tolerated cross-tenant leakage or financial integrity violations. Logical backup alone does not establish RPO/PITR readiness.

## Next execution
1. Audit existing roadmap and migration workflow inventories; reconcile rather than replace existing product requirements.
2. Implement automated backup/restore evidence and historical coverage traceability.
3. Close remaining database exit gates with explicit evidence or approved risk exceptions.
4. Deliver first customer-facing vertical slice in staging, then iterate toward pilot and commercial release.

Do not interpret passing database CI as product launch approval. No market research, customer acceptance, or production deployment is certified by this document.

## Logical recovery evidence (2026-12-10)
- Workflow: https://github.com/vikaschandra296/eTutorMgmtSystem/actions/runs/48498542204
- Commit: d36a515640743563c94509b402765196a0f0340d.
- PG16 restore 4 seconds, artifact 16379261189; PG18 restore 3 seconds, artifact 16379740350. Small synthetic dataset only; backup duration rounded to zero seconds.
- Both jobs passed independent cluster logical recovery, data, schema and tenant assertions. Production RPO/RTO, PITR and off-site encrypted retention are not certified.
