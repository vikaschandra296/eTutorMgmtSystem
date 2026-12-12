# Persistence and consistency policy

JPA/Hibernate is the default for standard domain persistence. Use Spring JDBC for explicit SQL, financial invariants, bulk operations and PostgreSQL-specific locking where justified. Neither technology determines consistency. Use synchronous authoritative outcomes where required; asynchronous outbox processing only where delayed visibility is acceptable. Financial integrity, tenant isolation and authorization are never relaxed.

Flyway owns schema changes, using the canonical versioned SQL migration directory and separate privileged deployment credentials. Hibernate validates mappings; no automatic DDL, open-session-in-view or shared entity/query cache. Do not baseline existing databases automatically.

JPA and JDBC must share one datasource and transaction manager for atomic mixed operations. Bind verified tenant context transaction-locally before tenant SQL; do not reuse an EntityManager across tenants. Test same physical connection, rollback, flush ordering, tenant isolation and restricted role permissions on PostgreSQL 16 and 18. Do not expose entities in REST responses.

The default application profile remains datasource-free. The explicit `runtime-db` profile creates a restricted PostgreSQL Hikari datasource and a JPA branch repository only when `ETUTOR_RUNTIME_DB_URL`, `ETUTOR_RUNTIME_DB_USER` and `ETUTOR_RUNTIME_DB_PASSWORD` are supplied; `ETUTOR_RUNTIME_DB_MAX_POOL` defaults to 10 and is bounded to 1–32. Remote JDBC connections require `sslmode=verify-full` and checked certificates. Runtime role validation rejects superuser, RLS bypass, schema/database CREATE and tenant-table ownership membership; this does not replace exact service-specific grant review. The datasource uses auto-commit disabled and startup Hibernate schema validation, not schema modification.

`TenantTransactionRunner` begins the shared Spring transaction, binds `app.tenant_id` with a transaction-local parameterized `set_config`, and rejects nested tenant transactions. Only an identity/membership authorization service may supply its verified context to business operations. Tests on PostgreSQL 16 and 18 cover actual Spring profile startup, independent restricted-role login, JPA-to-JDBC visibility, tenant isolation, connection reuse and rollback. The `runtime-db` profile supports the authorized workflows documented below. Staging and production release approval depend on the operational checks in the [deployment architecture](../docs/03-architecture/DEPLOYMENT_ARCHITECTURE.md).

External calls must not hold database locks; use transactional outbox and idempotent consumers.

### Apply the runtime grants

Use the [runtime grant script](src/main/resources/db/access/runtime-api.sql) after applying the canonical migrations. Provision a dedicated login through your deployment tooling and obtain its credentials from the secret store. Run the script from the repository root through a deployment administrator connection that has grant authority on the migrated objects.

```sh
psql -X -v ON_ERROR_STOP=1 -v runtime_role=etutor_api <<'SQL'
SELECT set_config('etutor.runtime_role', :'runtime_role', false);
\i backend/src/main/resources/db/access/runtime-api.sql
SQL
```

Set the database connection through the usual PostgreSQL service or environment settings before running this command. The script can be reapplied for the same login. It adds grants, so provision a fresh login or review and remove any preexisting access separately. The optional `etutor.invitation_relay` session setting defaults to false. Set it to true only when provisioning a login for an instance that sends invitations. Revoke those relay grants explicitly if that instance changes responsibilities.

The PostgreSQL 16 and 18 integration jobs apply this same script to a fresh login before exercising the Spring APIs and the finance workflow. Configure tenants, finance staff permissions, branch access, and real ledger mappings separately using the requirements below.

### Learning group capacity reads

The capacity endpoint requires the `runtime-db` profile and a configured JWT decoder. The identity provider must issue a signed `tenant_id` UUID claim for the selected tenant. The database checks active membership by issuer and subject, the `academic.capacity.manage` permission, and an explicit grant for the group's branch. Capacity and revision come from the same statement snapshot.

For this endpoint, grant the runtime login `USAGE` on `iam` and `academic`, and `SELECT` on `iam.membership`, `iam.membership_role`, `iam.role_permission`, `iam.branch_grant`, `academic.learning_group`, and `academic.capacity_guard`. Provision local role assignments and branch grants as part of tenant onboarding.

### Learning group capacity updates

Apply V043 before enabling the capacity PATCH endpoint. The write uses the same signed tenant claim, active membership, permission and branch grant as the read. The runtime login also needs `UPDATE (capacity)` on `academic.learning_group`, `USAGE` on `integration`, and `SELECT` on `integration.idempotency_request`. Grant `INSERT` only on its `tenant_id`, `actor_id`, `operation`, `idempotency_key` and `request_hash` columns, and `UPDATE` only on its `status`, `response_status`, `completed_at`, `resource_id` and `response_body` columns.

Clients send a unique `Idempotency-Key` with the desired capacity and the expected capacity and revision. Authorization is checked on every attempt, including replays. The write and its replay response commit together. A repeated key with the same request returns the original result, including its original revision. A stale precondition, unsafe reduction, or different request reusing a committed key returns HTTP 409.

### Onboarding and setup writes

Apply V044 before enabling the onboarding APIs. Platform provisioning uses a separately maintained issuer and subject allowlist in `platform.provisioning_actor`. Grant the runtime login `USAGE` on `platform` and `EXECUTE` on `platform.request_tenant_provisioning(text,text,text,bytea,text,text)` and `platform.active_runtime_tenant()`. Administrative allowlist changes are performed separately from the runtime login.

Tenant setup uses the signed tenant claim, an active tenant and membership, and the permissions `institution.branch.create`, `iam.admin.invite`, `academic.year.create`, `academic.program.create`, or `academic.group.create`. Learning group creation also requires the explicit branch grant. In addition to the capacity read and idempotency grants, grant `INSERT` on `institution.branch`, `iam.admin_invitation`, `academic.academic_year`, `academic.program` and `academic.learning_group`, `SELECT` on `institution.branch`, and `SELECT (tenant_id,id)` on `academic.academic_year` and `academic.program`. Grant `INSERT (tenant_id,membership_id,branch_id)` on `iam.branch_grant` for atomic creator access. Deploy that grant before upgrading branch creation. A provisioning request reserves a tenant in `PROVISIONING` status. An invitation creates a `PENDING` record for a separate delivery and acceptance workflow.

Tenant activation requires V045. Grant the runtime login `EXECUTE` on `platform.activate_tenant(text,text,uuid)`. Enable `can_activate` only for authorized platform actors. Activation transitions `PROVISIONING` to `ACTIVE` and increments the tenant version. Repeated calls return the existing active version. Suspended tenants require a separate workflow.

Administrator invitation acceptance requires V046. Grant the runtime login `EXECUTE` on `iam.accept_admin_invitation(uuid,text,text,text)`. Configure the tenant's `INSTITUTION_ADMIN` role and its permissions before invitations are accepted. The identity provider must issue the selected tenant, the recipient email, and a Boolean `email_verified` claim in the signed token. Acceptance expires after seven days. Email delivery and invitation revocation or reissue are separate operations.

First-admin bootstrap requires V047 and runtime `EXECUTE` on `platform.bootstrap_first_administrator(text,text,uuid,text)`. Enable `can_bootstrap_admin` for approved platform operators. Bootstrap nominates one verified-email recipient for an active tenant without memberships and records the requesting operator. It seeds the default institution administrator permissions when the tenant has no configured `INSTITUTION_ADMIN` role. The existing acceptance endpoint verifies the recipient and grants the role. Branch creation grants access to the creating membership. Existing branch grants and access for additional staff are managed separately. Bootstrap records the invitation and returns its identifier for handoff to the recipient.

Invitation dispatch requires V048. Creation and reissue enqueue `AdminInvitationDeliveryRequested` in the same transaction. Grant the app `EXECUTE` on `iam.reissue_expired_admin_invitation(uuid)`. An authorized institution admin can reissue an expired pending invitation through the reissue API. A platform operator reissues an expired first-admin invitation by repeating bootstrap for the same recipient. Reissue rotates the identifier, invalidating the old acceptance link.

Grant the notification consumer `USAGE` on `iam` and `EXECUTE` on `iam.pending_admin_invitation_email(uuid)`. Resolve the recipient in a transaction scoped to the event tenant. A null result means the invitation is expired, superseded, accepted, unavailable or belongs to an inactive tenant. V048 provides the durable queue and recipient lookup.

V049 adds the invitation email relay. Configure the following on an instance running the `runtime-db` profile:

| Environment variable | Value |
|---|---|
| `ETUTOR_INVITATION_EMAIL_ENABLED` | Set to `true` on the relay instance |
| `ETUTOR_INVITATION_EMAIL_RESEND_API_KEY` | Resend sending key from the deployment secret store |
| `ETUTOR_INVITATION_EMAIL_SENDER` | Verified sender address or display name and address |
| `ETUTOR_INVITATION_EMAIL_ACCEPTANCE_URL` | HTTPS acceptance page URL without a query string or fragment |

Grant the relay login `USAGE` on `integration` and `EXECUTE` on `integration.claim_invitation_email()`, `integration.invitation_email_recipient(uuid,uuid,uuid)` and `integration.finish_invitation_email(uuid,uuid,uuid,text)`. The relay adds `tenantId` and `invitationId` to the URL. The configured page signs in the recipient and calls the existing invitation acceptance API. Keep the sender and acceptance URL stable during retries.

The relay uses short database leases to share work across instances and sends outside the transaction. It supplies a stable event-scoped Resend idempotency key, caps attempts at six, and stops automatic recovery 12 hours after the first claim. Resend retains idempotency keys for 24 hours. `SENT` means the provider accepted the request. `SKIPPED` identifies an invitation that could no longer be dispatched. Review `FAILED` rows before any manual recovery because an earlier provider response may have been lost. This relay consumes invitation email events directly from the outbox. Any later Kafka relay may publish those events for observers, while the database relay remains the sole sender.

### Draft admission applications

The runtime login needs `USAGE` on `admission` and `INSERT (tenant_id,id,branch_id,group_id,application_no,applicant_name,status)` on `admission.application` in addition to existing academic reads and idempotency grants. Assign `admission.application.create` to the intended tenant roles. Creating a draft requires an explicit grant for its branch and a learning group in that branch. The application number is supplied by the client and is unique per tenant. The response omits applicant name.

Admission decisions require V050 and `EXECUTE` on `admission.transition_application(uuid,uuid,uuid,bigint,text)` for the runtime login. Assign `admission.application.submit`, `admission.application.review`, and `admission.application.approve` to the tenant roles responsible for each step. Every command requires branch access and an expected version. The database function accepts only `DRAFT → SUBMITTED → REVIEW → APPROVED`, and approval and its `AdmissionApproved` event commit together. Seat holds and enrollment use a separate workflow.

Seat reservation and enrollment require V051 and runtime `EXECUTE` on `admission.reserve_application_seat(uuid,uuid,uuid,bigint)` and `admission.enroll_approved_application(uuid,uuid,uuid,bigint,text,date)`. Assign `admission.application.reserve` and `admission.application.enroll` to the tenant roles responsible for these actions. Both commands require an approved application at the expected version and a branch grant. A hold lasts 30 minutes. Enrollment creates a new student and active enrollment under the supplied student number, commits the hold, and moves the application to `ENROLLING`. Existing-student matching and fee acknowledgement are separate workflows.

Enrollment fee initialization uses V052. Grant the runtime login `USAGE` on `finance` and `EXECUTE` on `finance.initialize_enrollment_fees(uuid,uuid,uuid,bigint,uuid)`. Assign `finance.enrollment.initialize` to the tenant finance roles. The operator chooses a published fee structure for the enrollment's group. The command copies its installment amounts and due dates, creates one fee account and demand per installment, advances the application to `ENROLLED`, and records `StudentEnrolled` atomically. Configure and publish the fee structure before this command. Payment collection is a separate workflow.

Offline cash collection requests use V053. Grant the runtime login `EXECUTE` on `finance.record_offline_cash(uuid,uuid,uuid,text,numeric)` and grant `finance.offline_collection.record` to the intended tenant roles. The transaction verifies branch access, records the maker, preserves the exact amount, and stores one pending payment per cash reference in that branch. Independent approval and posting use a separate command.

### Offline cash approval and receipts

Apply V054 and grant runtime `EXECUTE` on `finance.approve_offline_cash(uuid,uuid,uuid,date)`. Assign `finance.offline_collection.approve` to the appropriate checker roles. Configure `finance.offline_cash_posting_config` for each branch and currency using the branch's cash asset and unapplied collections liability account. The checker supplies the effective accounting date. Approval posts a balanced journal, settles the payment, and issues the next tenant-scoped `OFFLINE-CASH-` receipt in one transaction. Use the reserved receipt prefix for this command. The payment remains unapplied until a separate allocation workflow.

### Offline cash allocation

Apply V055 and grant runtime `EXECUTE` on `finance.request_offline_cash_allocation(uuid,uuid,uuid,uuid,numeric,date)` and `finance.approve_offline_cash_allocation(uuid,uuid,uuid)`. Assign `finance.offline_collection.allocate` to requesters and `finance.offline_collection.approve_allocation` to independent reviewers with explicit branch access. Pending requests have no effect on balances. The approver checks the current available cash and outstanding demand, including refunds and scholarship credits, when posting.

Configure `finance.offline_cash_allocation_config` for each branch, fee head and currency before enabling approval. It maps revenue fee heads to revenue accounts and deposit fee heads to dedicated liability accounts. This flow recognizes configured revenue when the cash is applied. Approval debits the unapplied liability account on the original settlement journal and credits the configured destination. The allocation, journal and approval record commit together. Each payment can fund several demands. Each payment and demand pair can have one posted allocation, and the original cash receipt covers the whole payment.

Apply V056 and grant the runtime role `EXECUTE` on `finance.pending_offline_cash_allocations(text,text,uuid,timestamptz,uuid,integer)` to enable the approval queue. Reviewers use their existing approval permission and branch grant. The queue returns pending requests from other staff, excludes payment and demand pairs that already have a posted allocation, and pages by request timestamp and ID. Balances are verified at approval so a request in the queue can still conflict if the available balance changed.
