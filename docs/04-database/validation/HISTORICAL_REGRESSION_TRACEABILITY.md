# Historical regression traceability

Evidence baseline: extended CI run 48491575354, 588 distinct automated IDs DB-T313–900 on PostgreSQL 16 and 18. Historical IDs DB-T001–312 remain operator-reported, not independently reproduced.

## Domain-level mapping (not individual assertion equivalence)

| Historical IDs | Domain | Existing reconstructed IDs | Remaining review |
|---|---|---|---|
| 001–003 | Tenant | 665–666 | Lifecycle and provisioning |
| 004–005,011–013 | Branch | 667–668 | Lifecycle and authorization |
| 006–008 | Branch RLS | 658–664 | Runtime grants and connection reuse |
| 009–010 | Subscription/entitlement | Not mapped | Interval and entitlement lifecycle |
| 014–019 | Academic | 669–670 | Academic lifecycle |
| 020–027 | Admission | 673–674 | Capacity concurrency |
| 028–037 | Student | 671–672 | Student lifecycle |
| 038–049 | Staff | 679–681 | Staff authorization and lifecycle |
| 050–064 | Finance | 675–676 | Map later financial suites individually |
| 065–072 | Refund | Not mapped here | Map later financial suites individually |
| 073–087 | Attendance | 682–685 | Lifecycle and eligibility |
| 088–102 | Examination | 677–678 | Score bounds and result lifecycle |
| 103–122 | Payroll | 686–689 | Payroll immutability and calculations |
| 123–144 | Library | 690–696 | Concurrent loans and policy |
| 145–168 | Transport | 697–701 | Capacity, licence, boarding |
| 169–192 | Hostel | 702–706 | Occupancy and maintenance eligibility |
| 193–220 | Assets | 707–711 | Stock and custody concurrency |
| 221–248 | Front office | 712–716 | Privacy and lifecycle |
| 249–278 | Health | 717–721,732–739 | Authorization and privacy |
| 279–312 | Engagement | 722–731 | Capacity and eligibility |

Sources: V001-V010_MANUAL_RESULTS.md and V011 through V017_MANUAL_RESULTS.md; FOUNDATION_RECONSTRUCTED_TESTS.sql; RLS_RESTRICTED_ROLE_TESTS.sql; REGRESSION_COVERAGE.md. Mapping is domain-level only. Review items derive from historical records and may already have later coverage; do not classify as confirmed implementation defects without checking current migrations and suites.

## Acceptance policy
- Preserve original IDs and manual provenance.
- Never count historical IDs as CI passes or infer one-to-one equivalence from domain overlap.
- Recover original SQL from history or source artifacts where possible.
- Assign new IDs to new behavioral assertions and map each to a current requirement and exact expected outcome.
- Prioritize tenant isolation, financial integrity, admission capacity, student privacy and onboarding for the initial commercial release.
- Original Phase 1/2 requirements are not established by this audit; exact product requirement traceability remains open.
