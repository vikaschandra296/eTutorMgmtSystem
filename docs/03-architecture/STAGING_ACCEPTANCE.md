# Staging acceptance

PostgreSQL 18 is the supported database for the first release and the required version for staging acceptance. PostgreSQL 16 compatibility may be revisited when a customer requires it.

The [Flyway migration validation workflow](../../.github/workflows/flyway-validation.yml) starts a disposable Spring API and PostgreSQL matrix on versions 16 and 18. It applies the canonical migrations and the same runtime grants and branch ledger mapping script used for deployment. The rehearsal uses synthetic school data, signed test tokens and a simulated email provider.

For persistent staging, provide a target database, backend deployment and test identity provider with separate requester and approver identities. Apply migrations through V067 and [provision the restricted API login](../../backend/PERSISTENCE_ARCHITECTURE.md#apply-the-runtime-grants). Configure the runtime database connection and the actual staging issuer and audience before running acceptance.

## Rehearse on a Windows laptop

Use Docker Desktop in Linux-container mode with its WSL 2 backend. Enable integration for your Ubuntu WSL distribution in Docker Desktop. Open Ubuntu, clone the repository into your Linux home directory, and check out `integration/product-foundation`.

Run the PostgreSQL 18 rehearsal for release acceptance. The script starts an isolated PostgreSQL project, runs the Java acceptance suite in a container, replaces PostgreSQL, and checks that the named volume preserved the expected financial rows. It requires Docker Compose with support for the `!reset` merge tag. Java and Maven run in a container.

```sh
bash deploy/staging/rehearse.sh 18
```

The rehearsal uses synthetic data and opens no host ports. It removes its own containers and volume afterward. This runs the API inside the acceptance suite. For an ongoing staging API on the laptop, use the separate persistent deployment setup below and configure a staging identity provider.

## Provision a persistent staging host

On an authorized Docker Compose host, keep one Compose project for each PostgreSQL major. Set `ETUTOR_STAGING_PG_MAJOR` to `16` or `18` and choose a distinct `ETUTOR_STAGING_API_PORT` for each project. Set `ETUTOR_STAGING_IMAGE` to the verified backend image tag and supply `ETUTOR_STAGING_JWT_ISSUER` and `ETUTOR_STAGING_JWT_AUDIENCE` from the staging identity provider. Set `ETUTOR_STAGING_DB_ADMIN_PASSWORD_FILE` and `ETUTOR_STAGING_DB_API_PASSWORD_FILE` to files managed outside the checkout. Ensure the mounted files are readable by their recipient service users and that the host directory restricts access.

From the checkout at the image commit, export `COMPOSE_FILE=deploy/staging/compose.yml` and run these commands for each PostgreSQL major.

```sh
docker compose config --quiet
docker compose up -d --wait db
docker compose run --rm migrate
docker compose exec db psql -X -v ON_ERROR_STOP=1 -U migration_admin -d etutor_staging
```

At the first setup of each database, create the runtime login in that psql session and use the interactive prompt to assign the password from the staging secret store.

```sql
CREATE ROLE etutor_api LOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOREPLICATION;
\password etutor_api
\q
```

Apply the runtime grants through the staging database container, then start the API.

```sh
{
  printf '%s\n' "SELECT set_config('etutor.runtime_role','etutor_api',false);"
  cat backend/src/main/resources/db/access/runtime-api.sql
} | docker compose exec -T db psql -X -v ON_ERROR_STOP=1 -U migration_admin -d etutor_staging

docker compose up -d api
curl --fail --show-error "http://127.0.0.1:${ETUTOR_STAGING_API_PORT}/actuator/health"
```

The API port binds to the host loopback for an HTTPS proxy or an authenticated tunnel. PostgreSQL has no published port. Keep the named database volumes when stopping the stack. Use a different project for each PostgreSQL major, and recreate the API container after replacing the database container because they share a network namespace.

The acceptance workflow starts the same database service, runs the full synthetic flow, recreates the database container, and checks the expected finance data remains in its named volume. It also exercises the staging migration service against the preserved database.

## Deploy the verified backend image

Use the `etutor-backend-<commit>-<arch>` artifact from a successful [Backend foundation workflow](../../.github/workflows/backend-foundation.yml) on `integration/product-foundation`. Select `arm64` for Oracle Ampere A1 or `amd64` for an x86-64 host. Verify `SHA256SUMS` in the downloaded artifact directory, then import the image into the deployment platform. For a Docker host, run `sha256sum -c SHA256SUMS` and `docker image load -i etutor-backend.tar.gz`. The image tag is the tested Git commit. CI starts the image as a non-root user and probes its HTTP health endpoint.

Set `SPRING_PROFILES_ACTIVE=runtime-db`, the restricted `ETUTOR_RUNTIME_DB_URL`, `ETUTOR_RUNTIME_DB_USER` and `ETUTOR_RUNTIME_DB_PASSWORD`, and `ETUTOR_SECURITY_JWT_ENABLED=true` with `ETUTOR_SECURITY_JWT_ISSUER` and `ETUTOR_SECURITY_JWT_AUDIENCE`. Supply credentials from the staging secret store. Mount the PostgreSQL server CA for remote connections and reference it in the JDBC URL with `sslmode=verify-full`. Run with a read-only root filesystem and writable temporary storage for `/tmp`. Route staging HTTPS traffic to port 8080 and use `/actuator/health` for the startup check.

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

Connect to staging with an authorized finance deployment account. Run from the repository root with the path to the synthetic or approved mapping in `ETUTOR_LEDGER_MAPPING_FILE`. Keep synthetic mappings in staging until finance approves the real branch mappings for go-live. If PostgreSQL is running in Compose, use `docker compose exec -T db psql -U migration_admin -d etutor_staging` as the database client and send the mapping script through standard input.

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
