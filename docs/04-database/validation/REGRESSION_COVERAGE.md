# Regression evidence baseline

Verified commit: 35b18b5a9d1984f63de8848887401510c79af69c
CI run: https://github.com/vikaschandra296/eTutorMgmtSystem/actions/runs/48276993567

PostgreSQL 16 and 18 each emitted 419 distinct passing test IDs with no SQL errors. Both jobs succeeded.

| Evidence | IDs | Count |
|---|---|---:|
| Historical operator-reported manual | DB-T001–312 | 312 |
| Existing automated | DB-T313–664 | 352 |
| Reconstructed automated | DB-T665–731 | 67 |

Historical and reconstructed cases are not proven equivalent. Do not represent 731 as automated coverage.

## Reconstructed domain mapping
| IDs | Domain |
|---|---|
| 665–668 | Tenant and branch |
| 669–672 | Academic hierarchy and enrollment |
| 673–674 | Admission |
| 675–676 | Finance |
| 677–678 | Grading |
| 679–681 | HR |
| 682–685 | Attendance |
| 686–689 | Salary and pay periods |
| 690–696 | Library |
| 697–701 | Transport |
| 702–706 | Hostel |
| 707–711 | Assets |
| 712–716 | Front office |
| 717–721 | Health |
| 722–731 | Engagement, PTA and clubs |

## Outstanding acceptance gates
- Recover original assertions where possible; otherwise reconstruct missing behavioral coverage with new IDs.
- Extend restricted-role isolation beyond branch, including sensitive health and financial data.
- Concurrent duplicate loan, overlapping allocations, ledger posting and financial aggregate invariants.
- Business lifecycle rules, runtime authorization, Flyway clean installation, and traceability review.
- No production readiness or Phase 4 acceptance claim.
