# V032 financial transaction integrity — design baseline (pending implementation)

## Invariants
For each tenant and payment, allocations plus reserved refunds must not exceed settled payment amount. Reserved refund statuses: REQUESTED, APPROVED, SETTLED; REJECTED and FAILED release reservation. This is a conservative product decision: allocated funds must be explicitly released through an authorized workflow before refunding them.
For each demand, allocations plus scholarship fee credits must not exceed demand amount.
For each scholarship disbursement, fee credits must not exceed amount; only SETTLED FEE_CREDIT disbursements qualify.
Non-settled payments cannot carry allocations or reserved refunds. Parent amount/status updates must preserve these invariants. Existing foreign keys enforce account/currency identity where specified; they do not enforce aggregate limits.

## Concurrency design
Prefer a tenant-scoped financial serialization row, with a real UPDATE rather than an advisory lock alone, as a correctness-first pilot baseline. All mutations affecting these invariants must participate, including parent updates and deletes and child inserts, updates and deletes. Reject changes of tenant identity. Use invoker privileges and forced RLS for any new tenant-scoped table. Provision guard rows for existing and new tenants or use a transactional upsert. At READ COMMITTED, aggregate reads must occur after acquiring the guard in a separate volatile PL/pgSQL statement; at REPEATABLE READ/SERIALIZABLE, conflicting guard updates must abort rather than validate a stale snapshot. Application transactions must handle SQLSTATE 40001 and 40P01 with bounded retries. Validate existing data before enabling controls; never silently repair balances. Benchmark tenant-level contention before production and refine lock granularity only with equivalent proof.

## Acceptance
- Exact-limit success and one-unit overflow rejection for each invariant.
- Unsettled payment/disbursement rejection; parent amount/status reduction rejection.
- Refund reservation/release and combined refund/allocation limits.
- Combined scholarship/payment demand limits.
- Concurrent competing allocations, refund/allocation, scholarship/payment, and parent/child mutations; both winner orderings and rollback.
- Restricted-role RLS, isolation-level tests and migration upgrade with invalid legacy data.
- Re-run all existing SQL and Java tests on PostgreSQL 16 and 18. Existing fixtures may need explicit corrections if they encode invalid business states; preserve historical migration files.
- Update CI migration inventory and exact regression IDs only with executable suites.
- No production readiness claim until verification, authorization, audit/reversal workflows and contention testing are complete.

## Open decisions
Refund provider reconciliation, immutable financial history, scholarship award/budget aggregates, receipt eligibility, and ledger integration require separate acceptance coverage. Tenant-wide serialization is a proposed pilot tradeoff, not a measured scalability result.
