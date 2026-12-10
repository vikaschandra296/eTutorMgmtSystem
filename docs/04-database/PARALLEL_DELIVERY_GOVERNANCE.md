# Parallel delivery governance
Objective approved by product owner: accelerate delivery without compromising production quality, security, reliability or market readiness.

Baseline c8871b1cee738b886a47f0e9483717e22b67dddb. Standard CI run 48499331247 verified 599 distinct regression IDs DB-T313–911 on PG16/18. Extended run 48499356696 passed on PG16/18 with 599 distinct IDs and 11 Java tests per version.

| Branch | Ownership | Initial deliverable |
|---|---|---|
| feature/04-database-foundation | Migrations, regression inventory, integration CI | Admission and enrollment audit next |
| feature/04-security-hardening | Security acceptance and runtime role design | 23141cd |
| feature/04-disaster-recovery | PITR and recovery evidence | f3fa7b0 |
| feature/05-api-contracts | Draft API contracts and contract tests | b71b472 |
| feature/product-commercial-readiness | Release scope and commercial acceptance | 02aae2c |

Independent branches start from the same pinned baseline; they are not merged or approved merely by creation. Database foundation owns migration numbering and shared regression IDs. Coordinate changes to shared workflows; integrate through reviewed PRs against the appropriate baseline, rerun required checks on the integrated commit. Existing workflow branch filters do not automatically validate all new branches; add targeted checks before accepting executable changes. Avoid duplicate extended benchmarks for documentation-only changes where workflow policy permits.

Mandatory release gates: functional acceptance, security/privacy, reliability/recovery, workload SLOs, operational readiness, customer/pilot and commercial acceptance. Track implemented versus verified versus approved separately. Do not waive critical integrity or tenant isolation failures. No background implementation is implied by branch creation.

Next: admission audit, runtime role inventory, isolated PITR rehearsal, draft first vertical-slice API contracts, reconcile commercial scope with product requirements. Final API approval depends on requirements/domain review; production release depends on integrated evidence.

## Pre-task review and optimization policy
Before significant changes record customer/business value, requirement and architecture alignment, security/privacy and integrity impact, dependencies, alternatives, cost, acceptance criteria and rollback. Scale review depth to risk. Reject or redefine misaligned tasks. Parallelize only independent work; review integrated evidence before acceptance.

Mandatory optimization: correct security, integrity, reliability, resource exhaustion, material cost and agreed performance/capacity gate failures. Beneficial optimization: prioritize measurable customer or operational value. Avoid speculative optimization without evidence. Measure before and after; preserve correctness and security. Do not use speed as justification to waive mandatory gates. Proposed SLOs require representative workload and product approval.

Build faster. Build securely. Build reliably. Build for the market.
