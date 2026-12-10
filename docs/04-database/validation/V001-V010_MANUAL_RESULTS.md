# V001–V010 manual validation

Environment: Windows, PostgreSQL 18.1, pgAdmin 4, etutor_test. Evidence: operator-reported NOTICE outputs and rollback results in development conversation; not independently executed by CI.

| Test IDs | Domain | Passed | Reported ms |
|---|---|---:|---:|
| T001–T003 | Tenant | 3 | 170 |
| T004–T005,T011–T013 | Branch | 5 | 1110 |
| T006–T008 | Branch RLS | 3 | 184 |
| T009–T010 | Subscription and entitlement | 2 | 1282 |
| T014–T019 | Academic | 6 | 129 |
| T020–T027 | Admission | 8 | 147 |
| T028–T037 | Student | 10 | 928 |
| T038–T049 | Staff | 12 | 938 |
| T050–T064 | Finance | 15 | 678 |
| T065–T072 | Refund | 8 | 1126 |
| T073–T087 | Attendance | 15 | 637 |
| T088–T102 | Examination | 15 | 252 |
| T103–T122 | Payroll | 20 | 200 |
| Total | | 122 | 7781 |

All 122 reported passed; no reported failures in these batches. All batches reported rollback. Structural inventory reported 11 schemas, 58 tables, 57 RLS-enabled/forced tables. RLS behavior tested on branch only. T121 generated net 45000.0000. Durations are not benchmarks.

Open release blockers: seat capacity concurrency, financial allocation/refund limits and immutable balanced ledger, assessment score upper bound, result immutability and exam-specific revisions, leave balances and overlap, payroll immutability and statutory calculations, runtime role grants and audit immutability. Remaining domain migrations, reproducible regression scripts, clean Flyway install and PostgreSQL 16 compatibility are pending. This is a manual milestone record, not production certification.
