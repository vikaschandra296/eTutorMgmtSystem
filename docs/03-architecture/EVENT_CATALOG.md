# Event contract baseline
Envelope: eventId UUID, eventType, schemaVersion, occurredAt UTC, tenantId, aggregateId, aggregateVersion, correlationId, causationId, payload. BranchId where applicable. Partition by tenant + aggregate ID. No medical details, passwords or unnecessary PII.
| Event | Producer | Consumers |
|---|---|---|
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
