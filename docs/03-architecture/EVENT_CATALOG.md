# Event contract baseline
Envelope: eventId UUID, eventType, schemaVersion, occurredAt UTC, tenantId, aggregateId, aggregateVersion, correlationId, causationId, payload. BranchId where applicable. Partition by tenant + aggregate ID. No medical details, passwords or unnecessary PII.
| Event | Producer | Consumers |
|---|---|---|
| AdminInvitationDeliveryRequested | identity | notification |
| TenantProvisioned | platform | institution, identity |
| AdmissionApproved | admission | admission saga |
| StudentEnrolled | student | admission, finance, reporting |
| AttendanceRecorded | attendance | reporting |
| StudentAbsent | attendance | notification |
| FeeDemandCreated | finance | reporting |
| PaymentPosted | finance | notification, reporting |
| ExamResultPublished | examination | reporting, notification |
| StudentPromoted | student | academic, finance |
| LeaveApproved | hr | attendance |
| PayrollFinalized | hr | notification |
| CertificateIssued | examination | document |
At-least-once delivery: outbox in same transaction, consumer inbox unique event ID, offset commit after DB commit. Bounded retries with jitter, DLQ and authorized replay. JSON Schema definitions pending Phase 5.

`AdminInvitationDeliveryRequested` v1 carries only `invitationId` in its payload. The event ID is also the invitation ID. Resolve the current recipient immediately before sending, and acknowledge stale events without submitting them to the provider.

`AdmissionApproved` v1 carries `applicationId`, `branchId` and `groupId`. The aggregate version is the application's committed version. The approval transaction records the event for the admission saga.

`EnrollmentFeeInitializationRequested` v1 carries `applicationId`, `branchId`, `groupId` and `enrollmentId`. The enrollment command records it atomically with the application status change. The application remains `ENROLLING` until fee initialization is acknowledged.

`StudentEnrolled` v1 records the completed enrollment after fee initialization. Its payload carries `applicationId`, `branchId`, `groupId`, `enrollmentId` and `feeAccountId`.

`PaymentPosted` v1 for offline cash carries `paymentId`, `branchId`, `journalId`, `receiptId`, `amount` and `currency`. Its amount is a decimal string. The event commits with settlement, the journal and the receipt.
