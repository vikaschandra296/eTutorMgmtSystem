# eTutor staging UI

This loopback UI uses the staging backend and a dedicated Keycloak browser client. Run it in Ubuntu on the Windows staging laptop with Node.js 22 or later and the staging stack already running.

```bash
cd ~/eTutorMgmtSystem
NODE_EXTRA_CA_CERTS="$HOME/.local/share/etutor-staging/tls/ca.crt" node ui/staging/server.mjs
```

Open http://127.0.0.1:18081 in the Windows browser. The gateway defaults to the staging API on port 18080 and Keycloak at `https://localhost:8443/realms/etutor-staging`. You can override them with `ETUTOR_STAGING_API_PORT` and `ETUTOR_STAGING_JWT_ISSUER`. Keep the gateway on local loopback.

## Configure browser sign-in

Deploy the backend from this checkout, apply migrations through V067, and reapply the restricted runtime grants before starting the UI. The browser login calls GET /v1/institution/staff-access and needs the new backend image. The manual PostgreSQL 18 walkthrough predating this change needs the updated stack.

In the staging realm, create an OpenID Connect client with ID `etutor-staging-web`. Enable Standard flow and require PKCE S256. Set Client authentication off for this loopback public client. Leave direct password grants, implicit flow and the device grant off. Register the exact redirect URI `http://127.0.0.1:18081/auth/callback`. If overriding the UI port, update the registered URI to match. Configure the same `etutor-api` audience and administrator-managed `tenant_id` access-token mappers as the staging CLI client. eTutor keeps the access token in the gateway process. Keycloak hosts credential entry and remains the token issuer. Click **Sign out** to close the eTutor session. The next eTutor sign-in asks for credentials again.

eTutor reads the active membership and permissions from its own database. Branch pickers include only the signed-in membership’s assigned branches. Role permissions and branch grants are checked again by the API on each operation, regardless of the workspace displayed. Administrators with `iam.admin.invite` can create an administrator invitation. Invitation delivery still depends on the existing mail relay. An administrator explicitly granted `iam.branch.manage` can grant or revoke an existing staff member’s access to branches the administrator manages. Use the target's membership ID from **My access**. The endpoint forbids changes to the signed-in administrator’s own branch grants. Role provisioning and changes still use the deployment administrator process.

## Browser acceptance

Prepare a synthetic branch and learning group with an available seat, a published synthetic fee structure, authorized staging users with the staging tenant claim, and the branch accounting mappings. Save the branch, group, and fee structure IDs for the walkthrough. The existing staging API accepts record IDs. It currently provides an allocation queue and shows demand IDs on the approver’s fee statement.

For each role, select **Sign in to eTutor**, enter that test account’s credentials on the hosted sign-in screen, and verify the browser returns automatically. In **My access**, confirm the expected workspace and branch names. Sign out between accounts. Use a second synthetic branch without a grant as a negative case. For each role, also exercise its API operation against the unassigned branch and a resource from a separate synthetic tenant, expecting rejection and no state change. The branch picker is a usability check, while the API checks establish isolation.

1. **Admissions administrator** (`staging-owner`). Create a draft with a unique application number and synthetic applicant. Submit, start review, approve, reserve a seat, enroll using a new student number, and initialize fees. Verify `ENROLLED` and save the fee account ID. Use the staging fee demand query to obtain the demand ID and amount for this account.
2. **Cashier** (`staging-cashier`). Record the demand amount using the fee account ID and a unique cash reference. Verify `PENDING` and pass the payment ID to the approver.
3. **Approver** (`staging-approver`). Approve that collection with the branch ID and effective date. Verify `SETTLED` and the receipt number.
4. **Cashier**. Request allocation to the fee demand using the same payment ID and demand amount. Verify `PENDING`.
5. **Approver**. Load the branch allocation queue, approve the matching request, verify `POSTED` and the journal ID, then confirm the request leaves the queue.
6. As the approver, open **Fee balance and payments**. Enter the branch ID and fee account ID from enrollment. Verify the demand balance falls by the posted amount. Check the journal independently in the staging database.

   Apply V057 and reapply backend/src/main/resources/db/access/runtime-api.sql before using this feature. Restart the API and staging server. GET /v1/finance/fee-statement requires branchId and feeAccountId. Results include all demands, applied totals and up to 25 offline cash payments ordered newest first. Pass nextPaymentId as afterPaymentId for the next page. Reuse the View statement button to refresh. Only settled payments with complete receipt details support downloads.
7. Check the backend's separation of duties independently from the UI. The cashier should receive a forbidden response on approval and the approver should be unable to approve a payment they recorded themselves. Use disposable synthetic records for negative checks.

The UI gives inline errors and reuses a command's idempotency key when retrying unchanged input within the form. Open a separate UI tab to work on another application without replacing the current one.

## Student directory

Apply V058 and reapply backend/src/main/resources/db/access/runtime-api.sql with the restricted runtime login configured. Restart the backend and staging UI. Sign in as staging-owner, open Student directory and enter a branch ID plus all or part of the student's number, legal name or preferred name. Open a result to see the most recent enrollment by start date in that branch. Save edits to the preferred name and guardian details. Empty strings clear those fields. A stale revision requires reloading before editing again.

All three JSON endpoints use POST so names and contact details stay out of URLs. Access requires an active membership with admission.application.enroll and a grant for the requested branch.

- /v1/students/search takes branchId, query and optional afterStudentId. Pass nextStudentId from the response to fetch another 20 students.
- /v1/students/profile takes branchId and studentId.
- /v1/students/profile/update takes branchId, studentId, revision, preferredName, guardianName and guardianPhone. Supply a fresh Idempotency-Key for each edit and reuse it for identical retries. A nonempty phone must have 7 to 15 digits with an optional leading plus sign.

## Attendance

Apply V059, reapply runtime-api.sql, then restart the backend and UI. Use synthetic records only. Staff with enrollment permission and a matching branch grant can open Attendance as staging-owner. Choose the branch, learning group and date. The staging register accepts future dates for test cohorts. Bulk present fills empty marks only. Save updates the monthly report. The absence filter shows students with recorded absences and dates. Attendance percentage is (present + late) / (present + late + absent). Unmarked days and excused days do not count.

POST /v1/attendance/register takes branchId, groupId and date (YYYY-MM-DD). It returns daily and monthly data by enrollment. POST /v1/attendance/marks adds a marks array of 1–1000 unique enrollmentId, mark and revision entries. Marks are PRESENT, ABSENT, LATE or EXCUSED. Start at revision zero. Reuse the Idempotency-Key for identical retries. Reload after a 409 before correcting marks.

## Concessions, discounts and scholarships

Apply V060, reapply runtime-api.sql and restart the API and UI. Assign finance.relief.request to the cashier role and finance.relief.decide to a separate approver role with finance.offline_collection.approve_allocation for statement access. Both need a matching branch grant. No new business permissions are granted automatically.

1. As cashier, open Fee reductions. Select the category, fixed amount or percentage of the original demand, and a reason. Use a reference instead of sensitive personal details.
2. As approver, open Fee balance and payments for the same branch and account. Review the demand ID, reason, category and computed amount. Approve or reject once. The requester cannot decide their own request.
3. Check the statement. Only approved reductions lower the fee due. Original charges, cash totals and receipts stay unchanged. Percentages round to four decimal places. Only one pending request per category and demand is allowed. Decisions are final in this version. Scholarships are fee reductions without a disbursement or external sponsor payment.

POST /v1/finance/relief accepts branchId, feeAccountId, demandId, category (CONCESSION, DISCOUNT, SCHOLARSHIP), basis (FIXED, PERCENT), decimal string value and reason. POST /v1/finance/relief/decision accepts branchId, feeAccountId, requestId and decision (APPROVED, REJECTED). Reuse the same Idempotency-Key for an identical retry. The fee statement includes adjustments and reliefTotal.

## Staff notifications and reminders

Apply V061 and reapply runtime-api.sql. Restart the API and UI. Open Notifications, enter a branch ID and refresh. While the signed-in tab is visible the selected branch refreshes every minute. Read state and snoozes belong to the individual staff member. Remind tomorrow returns the item as unread at midnight in Asia/Kolkata. No external messages are sent.

The inbox shows the current application status and recorded absences for staff with enrollment permission. Allocation reviewers see confirmed cash receipts and positive fee balances after applied cash and approved reductions. Cash recorders see confirmations of their own payments. Upcoming fees become due soon at seven days, then due today, then overdue. A changed fee balance or phase creates a fresh unread item. Corrected absences and fully covered demands drop out. This is a current view rather than an audit history.

POST /v1/notifications takes branchId, category (ALL, UNREAD, SNOOZED, FEES, PAYMENT, ADMISSION or ABSENCE), offset (multiple of 25) and action (LIST, READ, UNREAD or SNOOZE). For actions on one notification pass its key. The response includes unread, total and items.

## Teachers and timetable

Apply V062 and reapply runtime-api.sql. Restart the API and UI. Grant academic.timetable.manage to the designated administrator role with a branch grant. No user gets the permission automatically. Sign in as staging-owner and open Teachers and timetable. Load a branch, add a teacher, assign a subject to a class and schedule a weekly period. Filter by teacher or class. Remove or move periods before removing assignments or deactivating a teacher.

Staff codes identify branch-local teacher profiles. Profiles do not provision login accounts. Times are school-local. Periods repeat for the class academic year, Monday (1) through Sunday (7). Overlapping academic years share conflict checks within a branch. Back-to-back periods are allowed. Holidays and one-off substitutions are outside the weekly plan.

POST /v1/academic/timetable takes branchId. POST /v1/academic/timetable/change takes branchId, action and the relevant fields below. Supply an Idempotency-Key and reuse the same payload and key for retries.

- CREATE_TEACHER takes code, name and email (empty string allowed).
- EDIT_TEACHER takes id, revision, name, email and boolean active.
- ASSIGN takes teacherId, groupId and subject. UNASSIGN takes id.
- SCHEDULE takes assignmentId, integer day, start and end in HH:mm, and room. RESCHEDULE also takes id and revision.
- REMOVE_PERIOD takes id and revision.

## Examinations and results

Apply V063 and reapply runtime-api.sql. Grant academic.exam.manage to the designated staff role with a branch grant. In the staging owner dashboard, open Examinations and results. Schedule a class and subject within its academic year, then add eligible students and save marks or absences. Repeat the roster action to include new eligible enrollments before publishing. Publication locks results. Open a student's report card to print all their published branch results. The class average excludes absences.

Scored results below the configured pass mark fail. Passing grades are A at 90%, B at 75%, C at 60% and D below 60%. Publish only after reviewing the roster. The scheduler checks collisions with other exams for the same class or room.

## Academic calendar

Apply V064 and reapply runtime-api.sql. Grant academic.calendar.manage to the designated role and assign a branch grant. In Academic calendar, load a branch and month, then add holidays, closures or school events. Date ranges are inclusive and must fit the selected academic year. Cancelled entries remain visible with a status. Calendar entries are informational and do not move classes or exams automatically.

POST /v1/academic/calendar accepts branchId and month (YYYY-MM). POST /v1/academic/calendar/entry accepts branchId, revision, cancelled, yearId, category, title, start, end and description. Create at revision zero. Edits add id and use the displayed revision. Cancellation sends branchId, id, revision and cancelled=true. Reuse the Idempotency-Key for identical retries.

## Homework and assignments

Apply V065 and reapply runtime-api.sql. Grant academic.homework.manage to designated staff with a branch grant. Open Homework and assignments, load a branch and due month, then create a draft for a class with a timetable subject assignment. The due date must fall in that class's academic year. Publication freezes the assignment details and captures active enrollments that start on or before the due date. The staff screen tracks completion and allows corrections. Incomplete work becomes overdue after its due date in Asia/Kolkata. Publication makes the assignment available in the staff workflow. Student submissions and family delivery require separate channels.

POST /v1/academic/homework accepts branchId, month (YYYY-MM) and optional id for the roster and instructions. POST /v1/academic/homework/change uses branchId and action. CREATE takes groupId, subject, title, due and instructions. EDIT adds id and revision. PUBLISH takes id and revision. COMPLETE adds marks with unique enrollment IDs and boolean completed values. Write requests require an Idempotency-Key.

## Teacher workspace

Apply V066 and reapply runtime-api.sql. Provision the synthetic staging-teacher account through Keycloak and tenant membership through the existing identity process. A deployment administrator assigns academic.teacher.work and the branch grant to the membership, then inserts the verified tenant, branch, teacher profile and membership IDs into academic.teacher_account. Use the existing restricted runtime grant script. The runtime login cannot create or change teacher-account links. Remove the link or branch grant to revoke access, or remove an individual subject assignment to revoke that class and subject. Keep teacher roles separate from administrative permissions.

Teachers can view their own periods, mark attendance for assigned classes, manage homework for assigned class and subject pairs, and enter marks into rosters prepared by an exam administrator. Exam scheduling, roster preparation, publication and full report cards are administrator workflows. The workspace verifies the signed-in tenant membership independently of the staging account name. Teacher availability follows the active profile and current subject assignments.
