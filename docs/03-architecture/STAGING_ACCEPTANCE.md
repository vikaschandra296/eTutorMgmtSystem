# Staging acceptance

The [Flyway migration validation workflow](../../.github/workflows/flyway-validation.yml) starts a disposable Spring API and PostgreSQL matrix on versions 16 and 18. It applies the canonical migrations and the same runtime grants and branch ledger mapping script used for deployment. The rehearsal uses synthetic school data, signed test tokens and a simulated email provider.

For persistent staging, provide a target database, backend deployment and test identity provider with separate requester and approver identities. Apply migrations through V056 and [provision the restricted API login](../../backend/PERSISTENCE_ARCHITECTURE.md#apply-the-runtime-grants). Configure the runtime database connection and the actual staging issuer and audience before running acceptance.

## Apply branch ledger mappings

Prepare one approved JSON file per branch and currency. Use existing ledger account and fee head codes for that tenant. For example, this synthetic mapping uses an asset for cash, a liability for unapplied cash, a revenue account for tuition and a separate liability for deposits.

```json
{
  "tenantSlug": "sandbox-school",
  "branchCode": "MAIN",
  "currency": "INR",
  "cashAccountCode": "CASH",
  "unappliedAccountCode": "UNAPPLIED",
  "allocations": [
    {"feeHeadCode": "TUITION", "ledgerAccountCode": "TUITION"},
    {"feeHeadCode": "DEPOSIT", "ledgerAccountCode": "DEPOSITS"}
  ]
}
```

Connect to staging with an authorized finance deployment account. Run from the repository root with the path to the approved mapping in `ETUTOR_LEDGER_MAPPING_FILE`.

```sh
psql -X -v ON_ERROR_STOP=1 -v ledger_mapping="$(cat "$ETUTOR_LEDGER_MAPPING_FILE")" <<'SQL'
SELECT set_config('etutor.offline_cash_ledger', :'ledger_mapping', false);
\i backend/src/main/resources/db/finance/offline-cash-ledger.sql
SQL
```

Each application is atomic. Identical mappings can be reapplied. A conflicting mapping, a wrong currency or account type, an unknown fee head, or an inactive branch causes the operation to fail. Route changes to existing mappings through the finance change process because settlements retain the original journal accounts.

## Acceptance evidence

| Workflow | Expected evidence |
|---|---|
| Onboard | Activate a test school, bootstrap its administrator, accept the invitation, and verify branch access. |
| Admit | Submit and approve a test application, reserve the last available seat under contention, enroll the student, and initialize fee demands. |
| Settle cash | Record cash as the maker. Approve it as a different user. Check the receipt and cash asset and unapplied liability journal lines. |
| Allocate cash | Submit an allocation, find it in the branch approval queue, and approve it as an independent reviewer. Verify the demand balance, allocation, and balanced journal. Repeat the approved request with its original idempotency key. |
| Verify isolation | Use a different tenant and a branch without access. Verify neither can view or apply the allocation. |

Record the build commit, database version, staging target, and test outcomes before go-live approval. Persistent staging acceptance includes the actual identity provider, email delivery and approved chart-of-accounts mappings used in that environment.
