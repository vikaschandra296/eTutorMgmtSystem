# Point-in-time recovery acceptance plan
Status: planned. Logical recovery run 48498542204 passed on PG16/18; this does not prove PITR.

Use isolated synthetic clusters, physical base backup and continuous WAL archive. Record a committed marker before target time and a second marker after it. Restore to the selected recovery point, verify first marker present and second absent, verify tenant isolation and financial invariants, record elapsed time and archive lag. Fail on missing WAL or unexpected timeline. Test restore credentials and encrypted off-site retention in deployment environment; never publish customer data or credentials as CI artifacts.

Production runbook: declare incident, stop unsafe writes, select recovery point, restore isolated RDS instance, reconcile external payments/events, verify balances and access, authorize cutover, monitor and retain evidence. Proposed RPO 15 minutes and RTO 60 minutes require representative drills and stakeholder approval. Align with docs/03-architecture/FAILURE_RECOVERY.md.

## Verified rehearsal evidence
Run 48506194184 (commit 31490753788462819a2e543cadeb02a4801fb85c): PG16 and PG18 passed all 41 migrations, two-tenant financial and isolation assertions before and after physical recovery, and named restore point marker exclusion. Measured recovery stage 1 second on each synthetic fixture; not production RTO. Production-sized recovery, application writes replayed through WAL, encrypted offsite backup, retention and operational monitoring remain open.
