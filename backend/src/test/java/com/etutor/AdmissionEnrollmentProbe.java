package com.etutor;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.sql.SQLException;
import java.time.Duration;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.TimeUnit;
import org.springframework.core.io.ClassPathResource;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.datasource.DataSourceTransactionManager;
import org.springframework.jdbc.datasource.DriverManagerDataSource;
import org.springframework.transaction.support.TransactionTemplate;

import static com.etutor.OnboardingProbe.assertStatus;
import static com.etutor.OnboardingProbe.create;
import static org.junit.jupiter.api.Assertions.*;

final class AdmissionEnrollmentProbe {
    private static final String APPLICATIONS = "v1/admissions/applications";
    private static final ObjectMapper JSON = new ObjectMapper();

    static void verify(JdbcTemplate admin, DriverManagerDataSource source, HttpClient client, String base,
            String firstAdmin, String otherTenant, UUID tenant, UUID branch, UUID group, UUID first, String checker) throws Exception {
        verifyCalendar(admin, client, base, firstAdmin, otherTenant, tenant, branch);
        verifyTimetable(admin, client, base, firstAdmin, otherTenant, tenant, branch, group);
        var approved = Map.of("branchId", branch, "expectedVersion", 3);
        String firstHold = path(first, "seat-reservation");
        assertStatus(403, client, base, firstHold, firstAdmin, "no-permission", approved);
        admin.update("""
            INSERT INTO iam.role_permission (tenant_id,role_id,permission_code)
            SELECT r.tenant_id,r.id,p.permission FROM iam.role r CROSS JOIN (VALUES
                ('admission.application.reserve'),('admission.application.enroll')
            ) AS p(permission) WHERE r.tenant_id=? AND r.code='INSTITUTION_ADMIN'
            """, tenant);
        assertStatus(404, client, base, firstHold, otherTenant, "other-tenant", approved);
        UUID wrongBranch = admin.queryForObject("""
            SELECT id FROM institution.branch WHERE tenant_id=? AND code='SECOND'
            """, UUID.class, tenant);
        assertStatus(404, client, base, firstHold, firstAdmin, "other-branch",
            Map.of("branchId", wrongBranch, "expectedVersion", 3));
        var enrollment = Map.of("branchId", branch, "expectedVersion", 3,
            "studentNo", "FIRST-STUDENT", "startsOn", "2029-01-05");
        assertStatus(409, client, base, path(first, "enrollment"), firstAdmin, "no-seat", enrollment);

        var capacity = Map.of("capacity", 1, "expectedCapacity", 11, "expectedRevision", 1);
        assertStatus(200, client, base, "PATCH", "v1/academic/learning-groups/" + group + "/capacity",
            firstAdmin, "reduce-to-one", capacity);
        var draft = create(201, client, base, APPLICATIONS, firstAdmin, "race-create",
            Map.of("branchId", branch, "groupId", group, "applicationNo", "RACE-SECOND", "applicantName", "Second applicant"));
        UUID second = UUID.fromString(draft.required("id").asText());
        assertStatus(409, client, base, path(second, "seat-reservation"), firstAdmin, "draft-hold",
            Map.of("branchId", branch, "expectedVersion", 0));
        assertStatus(200, client, base, path(second, "submission"), firstAdmin, "race-submit",
            Map.of("branchId", branch, "expectedVersion", 0));
        assertStatus(200, client, base, path(second, "review"), firstAdmin, "race-review",
            Map.of("branchId", branch, "expectedVersion", 1));
        assertStatus(200, client, base, path(second, "approval"), firstAdmin, "race-approve",
            Map.of("branchId", branch, "expectedVersion", 2));

        HttpResponse<String> firstResult;
        HttpResponse<String> secondResult;
        try (var blocker = source.getConnection()) {
            blocker.setAutoCommit(false);
            try (var lock = blocker.prepareStatement("SELECT id FROM academic.learning_group WHERE tenant_id=? AND id=? FOR NO KEY UPDATE")) {
                lock.setObject(1, tenant);
                lock.setObject(2, group);
                lock.executeQuery().close();
            }
            var pendingFirst = client.sendAsync(reserveRequest(base, first, firstAdmin, approved), HttpResponse.BodyHandlers.ofString());
            var pendingSecond = client.sendAsync(reserveRequest(base, second, firstAdmin, approved), HttpResponse.BodyHandlers.ofString());
            awaitBothBlocked(admin, "admission.reserve_application_seat");
            blocker.commit();
            firstResult = pendingFirst.get(25, TimeUnit.SECONDS);
            secondResult = pendingSecond.get(25, TimeUnit.SECONDS);
        }
        assertEquals(List.of(200, 409), List.of(firstResult.statusCode(), secondResult.statusCode()).stream().sorted().toList(),
            () -> firstResult.body() + " / " + secondResult.body());
        UUID winner = firstResult.statusCode() == 200 ? first : second;
        UUID loser = winner.equals(first) ? second : first;
        var originalHold = JSON.readTree((winner.equals(first) ? firstResult : secondResult).body());
        assertEquals(1, admin.queryForObject("""
            SELECT count(*) FROM admission.seat_reservation WHERE tenant_id=? AND group_id=? AND status='HELD'
            """, Integer.class, tenant, group));
        assertEquals(originalHold, assertStatus(200, client, base, path(winner, "seat-reservation"), firstAdmin,
            "race-" + winner, approved));

        String conversion = path(winner, "enrollment");
        assertStatus(404, client, base, conversion, otherTenant, "other-tenant", enrollment);
        assertStatus(404, client, base, conversion, firstAdmin, "other-branch",
            Map.of("branchId", wrongBranch, "expectedVersion", 3, "studentNo", "FIRST-STUDENT", "startsOn", "2029-01-05"));
        new TransactionTemplate(new DataSourceTransactionManager(source)).executeWithoutResult(status -> {
            admin.queryForObject("SELECT set_config('app.tenant_id', ?, true)", String.class, tenant.toString());
            admin.update("""
                UPDATE admission.seat_reservation SET expires_at=clock_timestamp()-interval '1 minute'
                WHERE tenant_id=? AND application_id=?
                """, tenant, winner);
        });
        assertStatus(409, client, base, conversion, firstAdmin, "enroll", enrollment);
        var renewed = create(200, client, base, path(winner, "seat-reservation"), firstAdmin, "renewal", approved);
        assertTrue(OffsetDateTime.parse(renewed.required("expiresAt").asText())
            .isAfter(OffsetDateTime.parse(originalHold.required("expiresAt").asText())));

        var enrolled = create(202, client, base, conversion, firstAdmin, "enroll", enrollment);
        UUID enrollmentId = UUID.fromString(enrolled.required("enrollmentId").asText());
        assertEquals("ENROLLING", enrolled.required("status").asText());
        assertEquals(4, enrolled.required("version").longValue());
        verifyProfiles(client, base, firstAdmin, branch, wrongBranch, otherTenant, enrolled.required("studentId").asText());
        assertStatus(409, client, base, conversion, firstAdmin, "duplicate-enrollment", enrollment);
        assertStatus(409, client, base, path(loser, "seat-reservation"), firstAdmin, "after-enrollment", approved);
        assertEquals("COMMITTED", admin.queryForObject("""
            SELECT status FROM admission.seat_reservation WHERE tenant_id=? AND application_id=?
            """, String.class, tenant, winner));
        assertEquals(1, admin.queryForObject("""
            SELECT count(*) FROM student.enrollment WHERE tenant_id=? AND id=? AND application_id=? AND status='ACTIVE'
            """, Integer.class, tenant, enrollmentId, winner));
        assertEquals(1, admin.queryForObject("""
            SELECT count(*) FROM integration.outbox WHERE tenant_id=? AND aggregate_id=?
              AND event_type='EnrollmentFeeInitializationRequested' AND aggregate_version=4
              AND payload->>'enrollmentId'=?
            """, Integer.class, tenant, winner, enrollmentId.toString()));
        verifyFeeInitialization(admin, client, base, firstAdmin, otherTenant, tenant, branch, group, winner, enrollmentId, checker);
    }

    private static void verifyTimetable(JdbcTemplate admin, HttpClient client, String base, String owner, String other,
            UUID tenant, UUID branch, UUID group) throws Exception {
        String path = "v1/academic/timetable";
        String change = path + "/change";
        var scope = Map.of("branchId", branch);
        assertStatus(401, client, base, path, null, "anonymous", scope);
        assertStatus(403, client, base, path, owner, "no-plan", scope);
        admin.update("""
            INSERT INTO iam.role_permission(tenant_id,role_id,permission_code)
            SELECT tenant_id,id,'academic.timetable.manage' FROM iam.role WHERE tenant_id=? AND code='INSTITUTION_ADMIN'
            """, tenant);
        assertStatus(404, client, base, path, other, "foreign", scope);
        UUID second = UUID.randomUUID();
        admin.update("""
            INSERT INTO academic.learning_group(tenant_id,id,branch_id,year_id,program_id,code,capacity)
            SELECT tenant_id,?,branch_id,year_id,program_id,'PLAN-B',capacity FROM academic.learning_group
            WHERE tenant_id=? AND id=?
            """, second, tenant, group);
        var teacher = Map.of("branchId", branch, "action", "CREATE_TEACHER", "code", "T01", "name", "Alex", "email", "");
        var first = assertStatus(200, client, base, change, owner, "teacher-one", teacher);
        assertEquals(first, assertStatus(200, client, base, change, owner, "teacher-one", teacher));
        assertStatus(409, client, base, change, owner, "teacher-duplicate", teacher);
        String alex = first.required("id").asText();
        String sam = assertStatus(200, client, base, change, owner, "teacher-two",
            Map.of("branchId", branch, "action", "CREATE_TEACHER", "code", "T02", "name", "Sam", "email", "")).required("id").asText();
        var ids = new java.util.ArrayList<String>();
        for (var person : List.of(alex, sam)) {
            for (var classroom : List.of(group, second)) {
                ids.add(assertStatus(200, client, base, change, owner, "assignment-" + ids.size(),
                    Map.of("branchId", branch, "action", "ASSIGN", "teacherId", person, "groupId", classroom,
                        "subject", "Math")).required("id").asText());
            }
        }
        var slot = new java.util.HashMap<String,Object>(Map.of("branchId", branch, "action", "SCHEDULE",
            "assignmentId", ids.get(0), "day", 1, "start", "09:00", "end", "10:00", "room", "Lab 1"));
        var scheduled = assertStatus(200, client, base, change, owner, "slot-one", slot);
        slot.put("start", "09:30");
        slot.put("room", "Lab 2");
        slot.put("assignmentId", ids.get(1));
        assertStatus(409, client, base, change, owner, "teacher-conflict", slot);
        slot.put("assignmentId", ids.get(2));
        assertStatus(409, client, base, change, owner, "class-conflict", slot);
        slot.put("room", "lab  1");
        slot.put("assignmentId", ids.get(3));
        assertStatus(409, client, base, change, owner, "room-conflict", slot);
        slot.put("start", "10:00");
        assertStatus(400, client, base, change, owner, "empty-slot", slot);
        slot.put("end", "11:00");
        assertStatus(200, client, base, change, owner, "adjacent", slot);
        var plan = assertStatus(200, client, base, path, owner, "schedule", scope);
        assertEquals(2, plan.required("periods").size());
        assertEquals(4, plan.required("assignments").size());
        slot.put("action", "RESCHEDULE");
        slot.put("assignmentId", ids.get(0));
        slot.put("id", scheduled.required("id").asText());
        slot.put("revision", 1);
        slot.put("day", 2);
        assertStatus(200, client, base, change, owner, "move-lesson", slot);
        assertStatus(409, client, base, change, owner, "stale-move", slot);
        var retire = Map.of("branchId", branch, "action", "EDIT_TEACHER", "id", alex,
            "name", "Alex", "email", "", "active", false, "revision", 1);
        assertStatus(409, client, base, change, owner, "still-teaching", retire);
        assertStatus(200, client, base, change, owner, "remove-period", Map.of("action", "REMOVE_PERIOD",
            "branchId", branch, "id", scheduled.required("id").asText(), "revision", 2));
        assertStatus(200, client, base, change, owner, "retire", retire);
        assertStatus(409, client, base, change, owner, "stale-teacher", retire);
    }

    private static void verifyCalendar(JdbcTemplate admin, HttpClient client, String base, String owner, String other,
            UUID tenant, UUID branch) throws Exception {
        String path = "v1/academic/calendar";
        String entry = path + "/entry";
        var january = Map.of("branchId", branch, "month", "2029-01");
        var february = Map.of("branchId", branch, "month", "2029-02");
        assertStatus(401, client, base, path, null, "calendar-anonymous", january);
        assertStatus(403, client, base, path, owner, "calendar-denied", january);
        admin.update("""
            INSERT INTO iam.role_permission(tenant_id,role_id,permission_code)
            SELECT tenant_id,id,'academic.calendar.manage' FROM iam.role WHERE tenant_id=? AND code='INSTITUTION_ADMIN'
            """, tenant);
        assertStatus(403, client, base, path, other, "calendar-foreign", january);
        assertStatus(400, client, base, path, owner, "calendar-invalid-month", Map.of("branchId", branch, "month", "2029-13"));
        var year = assertStatus(200, client, base, path, owner, "calendar-years", january).required("years").get(0);
        var create = Map.of("branchId",branch,"yearId",year.required("id").asText(),"revision",0,"cancelled",false,
            "category","CLOSURE","title","Winter break","start","2029-01-30","end","2029-02-02","description","");
        var saved = assertStatus(200, client, base, entry, owner, "calendar-create", create);
        assertEquals(saved, assertStatus(200, client, base, entry, owner, "calendar-create", create));
        assertEquals(1, assertStatus(200, client, base, path, owner, "calendar-january", january).required("entries").size());
        assertEquals(1, assertStatus(200, client, base, path, owner, "calendar-february", february).required("entries").size());
        var update = new java.util.HashMap<String,Object>(create);
        update.put("id", saved.required("id").asText());
        update.put("revision", 1);
        update.put("end", "2030-01-01");
        assertStatus(404, client, base, entry, owner, "calendar-outside-year", update);
        update.put("end", "2029-02-01");
        update.put("title", "Revised break");
        assertStatus(200, client, base, entry, owner, "calendar-edit", update);
        assertStatus(409, client, base, entry, owner, "calendar-stale", update);
        var cancel = Map.of("branchId", branch, "id", saved.required("id").asText(), "revision", 2, "cancelled", true);
        assertStatus(200, client, base, entry, owner, "calendar-cancel", cancel);
        assertTrue(assertStatus(200, client, base, path, owner, "calendar-cancelled", february)
            .required("entries").get(0).required("cancelled").asBoolean());
    }

    private static void verifyTeacherWorkspace(JdbcTemplate admin, HttpClient client, String base, String owner, String teacherToken,
            UUID tenant, UUID branch, UUID group, UUID enrollment) throws Exception {
        String workspace = "v1/academic/teacher-workspace";
        String exams = "v1/academic/exams";
        String attendance = "v1/attendance/register";
        String homework = "v1/academic/homework/change";
        var scope = Map.of("branchId",branch);
        assertStatus(403, client, base, workspace, teacherToken, "teacher-no-role", scope);
        UUID member = admin.queryForObject("SELECT id FROM iam.membership WHERE tenant_id=? AND subject='cash-checker'",
            UUID.class, tenant);
        UUID role = UUID.randomUUID();
        admin.update("INSERT INTO iam.role VALUES (?,?,'TEACHER_TEST')", tenant, role);
        admin.update("INSERT INTO iam.membership_role VALUES (?,?,?)", tenant, member, role);
        admin.update("INSERT INTO iam.role_permission VALUES (?,?,'academic.teacher.work')", tenant, role);
        assertStatus(404, client, base, workspace, teacherToken, "teacher-unlinked", scope);
        UUID profile = UUID.randomUUID();
        UUID assignment = UUID.randomUUID();
        admin.update("""
            INSERT INTO academic.teacher_profile(tenant_id,branch_id,id,staff_code,display_name,email)
            VALUES (?,?,?,'FIXTURE-T','Test teacher','')
            """, tenant, branch, profile);
        admin.update("INSERT INTO academic.teacher_account(tenant_id,branch_id,teacher_id,member_id) VALUES (?,?,?,?)",
            tenant, branch, profile, member);
        admin.update("""
            INSERT INTO academic.teaching_assignment(tenant_id,branch_id,id,teacher_id,group_id,subject_name)
            VALUES (?,?,?,?,?,'Math')
            """, tenant, branch, assignment, profile, group);
        admin.update("""
            INSERT INTO academic.weekly_period(tenant_id,branch_id,assignment_id,weekday,starts_at,ends_at,room)
            VALUES (?,?,?,1,TIME '12:00',TIME '13:00','Room T')
            """, tenant, branch, assignment);
        var teacherView = assertStatus(200, client, base, workspace, teacherToken, "teacher-view", scope);
        assertEquals(1, teacherView.required("periods").size());
        var day = Map.of("branchId",branch,"groupId",group,"date","2029-02-05");
        assertStatus(200, client, base, attendance, teacherToken, "teacher-attendance", day);
        var attendanceMarks = new java.util.HashMap<String,Object>(day);
        attendanceMarks.put("marks",List.of(Map.of("enrollmentId",enrollment,"mark","PRESENT","revision",0)));
        assertStatus(200, client, base, "v1/attendance/marks", teacherToken, "teacher-attendance-write", attendanceMarks);
        UUID otherGroup = admin.queryForObject("SELECT id FROM academic.learning_group WHERE tenant_id=? AND code='PLAN-B'",
            UUID.class, tenant);
        assertStatus(404, client, base, attendance, teacherToken, "teacher-wrong-class",
            Map.of("branchId",branch,"groupId",otherGroup,"date","2029-02-05"));
        var work = new java.util.HashMap<String,Object>(Map.of("action","CREATE","branchId",branch,"groupId",group,
            "subject","Math","title","Teacher homework","instructions","Read page 1.","due","2029-02-05"));
        assertStatus(200, client, base, homework, teacherToken, "teacher-homework", work);
        work.put("subject","History");
        assertStatus(404, client, base, homework, teacherToken, "teacher-wrong-subject", work);
        work.put("subject","Math");
        var exam = Map.ofEntries(Map.entry("branchId",branch),Map.entry("action","SCHEDULE"),Map.entry("groupId",group),
            Map.entry("title","Teacher marks test"),Map.entry("subject","Math"),Map.entry("date","2029-02-06"),
            Map.entry("start","10:00"),Map.entry("end","11:00"),Map.entry("room","Room T"),
            Map.entry("max","50"),Map.entry("pass","20"));
        assertStatus(404, client, base, exams+"/change", teacherToken, "teacher-no-schedule", exam);
        var draft = assertStatus(200, client, base, exams+"/change", owner, "teacher-test-exam", exam);
        var cmd = new java.util.HashMap<String,Object>(Map.of("branchId",branch,"action","ROSTER",
            "id",draft.required("id").asText(),"revision",1));
        assertStatus(200, client, base, exams+"/change", owner, "teacher-exam-roster", cmd);
        cmd.put("action","MARK");
        cmd.put("revision",2);
        cmd.put("marks",List.of(Map.of("id",enrollment,"score","33","absent",false)));
        assertStatus(200, client, base, exams+"/change", teacherToken, "teacher-marks", cmd);
        cmd.remove("marks");
        cmd.put("revision",3);
        cmd.put("action","PUBLISH");
        assertStatus(404, client, base, exams+"/change", teacherToken, "teacher-no-publish", cmd);
        UUID unrelatedExam = UUID.randomUUID();
        admin.update("""
            INSERT INTO academic.exam(tenant_id,branch_id,id,group_id,subject,title,exam_day,starts_at,ends_at,room,maximum,pass_mark)
            VALUES (?,?,?,?,'History','Unrelated subject',DATE '2029-02-07',TIME '10:00',TIME '11:00','Room T',50,20)
            """, tenant, branch, unrelatedExam, group);
        assertStatus(404, client, base, exams+"/change", teacherToken, "teacher-unrelated-exam",
            Map.of("branchId",branch,"action","MARK","revision",1,"id",unrelatedExam,
                "marks",List.of(Map.of("id",enrollment,"score","25","absent",false))));
        var examList = assertStatus(200, client, base, exams, teacherToken, "teacher-exams", scope);
        assertEquals(2, examList.required("exams").size());
        assertTrue(examList.required("subjects").isEmpty());
        admin.update("DELETE FROM academic.teacher_account WHERE tenant_id=? AND branch_id=? AND teacher_id=?", tenant, branch, profile);
        assertStatus(404, client, base, homework, teacherToken, "teacher-homework", work);
        assertStatus(404, client, base, attendance, teacherToken, "teacher-revoked", day);
    }

    private static void verifyHomework(JdbcTemplate admin, HttpClient client, String base, String owner, String other,
            UUID tenant, UUID branch, UUID group, UUID enrollment) throws Exception {
        String board = "v1/academic/homework";
        String change = board + "/change";
        var month = Map.of("branchId",branch,"month","2029-02");
        assertStatus(401, client, base, board, null, "homework-anonymous", month);
        assertStatus(403, client, base, board, owner, "homework-denied", month);
        admin.update("""
            INSERT INTO iam.role_permission(tenant_id,role_id,permission_code)
            SELECT tenant_id,id,'academic.homework.manage' FROM iam.role WHERE tenant_id=? AND code='INSTITUTION_ADMIN'
            """, tenant);
        assertStatus(403, client, base, board, other, "homework-foreign", month);
        var draft = Map.of("branchId",branch,"action","CREATE","groupId",group,"subject","Math",
            "title","Fractions","instructions","Solve questions 1 to 5.","due","2029-02-02");
        var saved = assertStatus(200, client, base, change, owner, "homework-create", draft);
        assertEquals(saved, assertStatus(200, client, base, change, owner, "homework-create", draft));
        var id = saved.required("id").asText();
        var edit = new java.util.HashMap<String,Object>(draft);
        edit.put("action","EDIT");
        edit.put("id",id);
        edit.put("revision",1);
        edit.put("title","Equivalent fractions");
        assertStatus(200, client, base, change, owner, "homework-edit", edit);
        assertStatus(409, client, base, change, owner, "homework-edit-stale", edit);
        var publish = Map.of("branchId",branch,"action","PUBLISH","id",id,"revision",2);
        assertStatus(200, client, base, change, owner, "homework-publish", publish);
        edit.put("revision",3);
        assertStatus(409, client, base, change, owner, "homework-edit-published", edit);
        var detail = Map.of("branchId",branch,"month","2029-02","id",id);
        var roster = assertStatus(200, client, base, board, owner, "homework-roster", detail);
        assertEquals(1, roster.required("items").get(0).required("total").asInt());
        assertEquals(enrollment.toString(), roster.required("students").get(0).required("id").asText());
        assertTrue(assertStatus(200, client, base, board, owner, "homework-list", month).required("students").isEmpty());
        var marks = new java.util.HashMap<String,Object>(Map.of("branchId",branch,"id",id,"revision",3,
            "action","COMPLETE","marks",List.of(Map.of("id",enrollment,"completed",true),
                Map.of("id",UUID.randomUUID(),"completed",true))));
        assertStatus(404, client, base, change, owner, "homework-atomic", marks);
        marks.put("marks",List.of(Map.of("id",enrollment,"completed",true)));
        assertStatus(200, client, base, change, owner, "homework-complete", marks);
        assertStatus(409, client, base, change, owner, "homework-stale", marks);
        assertEquals(1, assertStatus(200, client, base, board, owner, "homework-completed", detail)
            .required("items").get(0).required("completed").asInt());
        marks.put("revision",4);
        marks.put("marks",List.of(Map.of("id",enrollment,"completed",false)));
        assertStatus(200, client, base, change, owner, "homework-reopen", marks);
        assertFalse(assertStatus(200, client, base, board, owner, "homework-pending", detail)
            .required("students").get(0).required("completed").asBoolean());
    }

    private static void verifyExams(JdbcTemplate admin, HttpClient client, String base, String owner, String other,
            UUID tenant, UUID branch, UUID group, UUID enrollment) throws Exception {
        String list = "v1/academic/exams";
        String change = list + "/change";
        var scope = Map.of("branchId", branch);
        assertStatus(401, client, base, list, null, "anonymous", scope);
        assertStatus(403, client, base, list, owner, "no-exams", scope);
        admin.update("""
            INSERT INTO iam.role_permission(tenant_id,role_id,permission_code)
            SELECT tenant_id,id,'academic.exam.manage' FROM iam.role WHERE tenant_id=? AND code='INSTITUTION_ADMIN'
            """, tenant);
        assertStatus(403, client, base, list, other, "foreign", scope);
        var schedule = Map.ofEntries(Map.entry("branchId", branch), Map.entry("action", "SCHEDULE"),
            Map.entry("groupId", group), Map.entry("subject", "Math"), Map.entry("title", "Midterm"),
            Map.entry("date", "2029-02-01"), Map.entry("start", "09:00"), Map.entry("end", "10:00"),
            Map.entry("room", "Room 1"), Map.entry("max", "100"), Map.entry("pass", "40"));
        var exam = assertStatus(200, client, base, change, owner, "schedule-exam", schedule);
        assertEquals(exam, assertStatus(200, client, base, change, owner, "schedule-exam", schedule));
        assertStatus(409, client, base, change, owner, "overlap", schedule);
        var body = new java.util.HashMap<String,Object>(Map.of("branchId", branch,
            "id", exam.required("id").asText(), "revision", 1, "action", "PUBLISH"));
        assertStatus(409, client, base, change, owner, "empty-publish", body);
        body.put("action", "ROSTER");
        assertStatus(200, client, base, change, owner, "exam-roster", body);
        body.put("revision", 2);
        body.put("action", "MARK");
        body.put("marks", List.of(Map.of("id", enrollment, "score", "101", "absent", false)));
        assertStatus(409, client, base, change, owner, "above-max", body);
        body.put("marks", List.of(Map.of("id", enrollment, "score", "86", "absent", false)));
        assertStatus(200, client, base, change, owner, "mark-exam", body);
        assertStatus(409, client, base, change, owner, "stale-exam", body);
        body.remove("marks");
        body.put("action", "PUBLISH");
        body.put("revision", 3);
        assertStatus(200, client, base, change, owner, "publish-exam", body);
        var result = assertStatus(200, client, base, list, owner, "exam-results", scope).required("exams").get(0);
        assertTrue(result.required("published").asBoolean());
        assertEquals("B", result.required("results").get(0).required("grade").asText());
        body.put("revision", 4);
        body.put("action", "ROSTER");
        assertStatus(409, client, base, change, owner, "locked", body);
    }

    private static void verifyRelief(JdbcTemplate admin, HttpClient client, String base, String maker, String approver,
            UUID tenant, UUID branch, UUID checkerRole, UUID account, UUID demand, String statement, String expected) throws Exception {
        String path = "v1/finance/relief";
        String decide = path + "/decision";
        var request = new java.util.HashMap<String,Object>(Map.of("branchId", branch, "feeAccountId", account,
            "demandId", demand, "category", "DISCOUNT", "basis", "PERCENT", "value", "10", "reason", "Test award"));
        assertStatus(403, client, base, path, maker, "no-award", request);
        admin.update("""
            INSERT INTO iam.role_permission(tenant_id,role_id,permission_code)
            SELECT r.tenant_id,r.id,p.code FROM iam.role r
            CROSS JOIN (VALUES ('finance.relief.request'),('finance.relief.decide')) p(code)
            WHERE r.tenant_id=? AND r.code='INSTITUTION_ADMIN'
            """, tenant);
        admin.update("INSERT INTO iam.role_permission VALUES (?,?,'finance.relief.decide')", tenant, checkerRole);
        var pending = assertStatus(202, client, base, path, maker, "discount", request);
        assertEquals(pending, assertStatus(202, client, base, path, maker, "discount", request));
        assertStatus(409, client, base, path, maker, "duplicate-discount", request);
        request.put("category", "SCHOLARSHIP");
        request.put("value", "101");
        assertStatus(400, client, base, path, maker, "bad-rate", request);
        request.put("value", "100");
        var scholarship = assertStatus(202, client, base, path, maker, "scholarship", request);
        var decision = new java.util.HashMap<String,Object>(Map.of("branchId", branch, "feeAccountId", account,
            "requestId", pending.required("requestId").asText(), "decision", "APPROVED"));
        var before = readQueue(200, client, statement, approver);
        assertEquals(2, before.required("adjustments").size());
        assertStatus(403, client, base, decide, maker, "self", decision);
        var approved = assertStatus(200, client, base, decide, approver, "approve-discount", decision);
        assertEquals(approved, assertStatus(200, client, base, decide, approver, "approve-discount", decision));
        decision.put("requestId", scholarship.required("requestId").asText());
        assertStatus(409, client, base, decide, approver, "excess", decision);
        decision.put("decision", "REJECTED");
        assertStatus(200, client, base, decide, approver, "reject", decision);
        request.put("category", "CONCESSION");
        request.put("basis", "FIXED");
        request.put("value", "5");
        var concession = assertStatus(202, client, base, path, maker, "concession", request);
        decision.put("requestId", concession.required("requestId").asText());
        decision.put("decision", "APPROVED");
        assertStatus(200, client, base, decide, approver, "approve-concession", decision);
        var after = readQueue(200, client, statement, approver);
        var feeItems = inbox(client, base, approver, branch, "FEES").required("items");
        var outstanding = java.math.BigDecimal.ZERO;
        for (var fee : feeItems) outstanding = outstanding.add(new java.math.BigDecimal(fee.required("outstanding").asText()));
        assertEquals(after.required("outstanding").asText(), outstanding.toPlainString());
        assertTrue(inbox(client, base, approver, branch, "PAYMENT").required("items").get(0).hasNonNull("receiptNumber"));
        assertEquals(0, inbox(client, base, approver, branch, "ADMISSION").required("total").asInt());
        var total = new java.math.BigDecimal(expected).add(new java.math.BigDecimal("5.0000"));
        assertEquals(total.toPlainString(), after.required("reliefTotal").asText());
        assertEquals(before.required("allocated"), after.required("allocated"));
        // A stale full-price allocation must fail before the original payment cap check.
        admin.execute(("""
            DO $test$
            DECLARE school uuid := '%s'; fee uuid := '%s'; charge uuid := '%s';
            BEGIN
                PERFORM set_config('app.tenant_id',school::text,true);
                INSERT INTO finance.allocation(tenant_id,payment_id,demand_id,account_id,amount)
                SELECT school,p.id,charge,fee,d.amount FROM finance.payment p JOIN finance.demand d
                    ON d.tenant_id=p.tenant_id AND d.account_id=p.account_id
                WHERE p.tenant_id=school AND p.account_id=fee AND d.id=charge LIMIT 1;
                RAISE EXCEPTION 'Adjusted fee cap was ignored';
            EXCEPTION WHEN check_violation THEN
                IF SQLERRM <> 'Allocation exceeds adjusted fee' THEN RAISE; END IF;
            END
            $test$;
            """).formatted(tenant, account, demand));
        assertEquals(new java.math.BigDecimal(before.required("outstanding").asText()).subtract(total).toPlainString(),
            after.required("outstanding").asText());
    }

    private static JsonNode inbox(HttpClient client, String base, String user, UUID branch, String category) throws Exception {
        return assertStatus(200, client, base, "v1/notifications", user, "list-notices",
            Map.of("branchId", branch, "category", category, "action", "LIST", "offset", 0));
    }

    private static void verifyAttendance(HttpClient client, String base, String owner, String other,
            UUID branch, UUID group, UUID enrollment) throws Exception {
        String register = "v1/attendance/register";
        String marks = "v1/attendance/marks";
        var day = Map.of("branchId", branch, "groupId", group, "date", "2029-01-06");
        assertStatus(401, client, base, register, null, "no-login", day);
        assertStatus(404, client, base, register, other, "other-school", day);
        assertStatus(404, client, base, register, owner, "unknown-group",
            Map.of("branchId", branch, "groupId", UUID.randomUUID(), "date", "2029-01-06"));
        var row = assertStatus(200, client, base, register, owner, "roster", day).get(0);
        assertEquals(enrollment.toString(), row.required("enrollmentId").asText());
        assertTrue(row.required("mark").isNull());
        var absent = Map.of("enrollmentId", enrollment, "mark", "ABSENT", "revision", 0);
        var batch = new java.util.HashMap<String,Object>(day);
        batch.put("marks", List.of(absent, absent));
        assertStatus(400, client, base, marks, owner, "duplicate-mark", batch);
        batch.put("marks", List.of(absent, Map.of("enrollmentId", UUID.randomUUID(), "mark", "PRESENT", "revision", 0)));
        assertStatus(404, client, base, marks, owner, "bad-mark", batch);
        batch.put("marks", List.of(absent));
        var saved = assertStatus(200, client, base, marks, owner, "mark-class", batch);
        assertEquals(1, saved.required("saved").asInt());
        assertEquals(saved, assertStatus(200, client, base, marks, owner, "mark-class", batch));
        assertStatus(409, client, base, marks, owner, "stale-mark", batch);
        String notices = "v1/notifications";
        var filter = new java.util.HashMap<String,Object>(Map.of("branchId", branch, "category", "ABSENCE", "action", "LIST", "offset", 0));
        assertStatus(401, client, base, notices, null, "anonymous", filter);
        assertStatus(404, client, base, notices, other, "foreign", filter);
        var absentNotice = inbox(client, base, owner, branch, "ABSENCE").required("items").get(0);
        assertEquals("2029-01-06", absentNotice.required("absentOn").asText());
        filter.put("key", absentNotice.required("key").asText());
        filter.put("action", "READ");
        assertStatus(200, client, base, notices, owner, "read", filter);
        assertTrue(inbox(client, base, owner, branch, "ABSENCE").required("items").get(0).required("seen").asBoolean());
        filter.put("action", "SNOOZE");
        assertStatus(200, client, base, notices, owner, "snooze", filter);
        assertEquals(0, inbox(client, base, owner, branch, "ABSENCE").required("total").asInt());
        assertEquals(1, inbox(client, base, owner, branch, "SNOOZED").required("total").asInt());
        filter.put("action", "UNREAD");
        assertStatus(200, client, base, notices, owner, "restore", filter);
        assertFalse(inbox(client, base, owner, branch, "ABSENCE").required("items").get(0).required("seen").asBoolean());
        assertTrue(inbox(client, base, owner, branch, "ADMISSION").required("total").asInt()>0);
        var report = assertStatus(200, client, base, register, owner, "absence", day).get(0);
        assertEquals("2029-01-06", report.required("absenceDates").get(0).asText());
        batch.put("marks", List.of(Map.of("enrollmentId", enrollment, "mark", "LATE", "revision", 1)));
        assertStatus(200, client, base, marks, owner, "correct-mark", batch);
        var corrected = assertStatus(200, client, base, register, owner, "corrected", day).get(0);
        assertEquals(0, inbox(client, base, owner, branch, "ABSENCE").required("total").asInt());
        assertStatus(404, client, base, notices, owner, "stale", filter);
        assertEquals(1, corrected.required("late").asInt());
        assertTrue(corrected.required("absenceDates").isEmpty());
        assertEquals(0, assertStatus(200, client, base, register, owner, "next-month",
            Map.of("branchId", branch, "groupId", group, "date", "2029-02-01")).get(0).required("late").asInt());
    }

    private static void verifyProfiles(HttpClient client, String base, String owner, UUID branch, UUID wrong,
            String otherTenant, String student) throws Exception {
        String search = "v1/students/search";
        String profile = "v1/students/profile";
        String update = profile + "/update";
        var query = Map.of("branchId", branch, "query", "first-stud");
        assertStatus(401, client, base, search, null, "anonymous", query);
        assertStatus(400, client, base, search, owner, "empty-search", Map.of("branchId", branch, "query", " "));
        var hit = assertStatus(200, client, base, search, owner, "lookup", query).required("items").get(0);
        assertEquals(student, hit.required("studentId").asText());
        assertFalse(hit.has("guardianPhone"));
        var target = Map.of("branchId", branch, "studentId", student);
        assertStatus(404, client, base, profile, otherTenant, "foreign-profile", target);
        assertStatus(404, client, base, profile, owner, "wrong-branch", Map.of("branchId", wrong, "studentId", student));
        assertEquals(0, assertStatus(200, client, base, profile, owner, "initial", target).required("revision").asInt());
        var edit = Map.of("branchId", branch, "studentId", student, "preferredName", "DemoStudent",
            "guardianName", "Test Guardian", "guardianPhone", "+911234567890", "revision", 0);
        var saved = assertStatus(200, client, base, update, owner, "profile-save", edit);
        assertEquals(saved, assertStatus(200, client, base, update, owner, "profile-save", edit));
        assertStatus(409, client, base, update, owner, "stale-profile", edit);
        var updated = assertStatus(200, client, base, profile, owner, "read-profile", target);
        assertEquals(1, updated.required("revision").asInt());
        assertEquals("Test Guardian", updated.required("guardianName").asText());
        assertEquals("FIRST-STUDENT", updated.required("studentNo").asText());
        assertEquals(1, assertStatus(200, client, base, search, owner, "by-name",
            Map.of("branchId", branch, "query", "demostudent")).required("items").size());
    }

    private static void verifyFeeInitialization(JdbcTemplate admin, HttpClient client, String base,
            String firstAdmin, String otherTenant, UUID tenant, UUID branch, UUID group,
            UUID application, UUID enrollment, String checker) throws Exception {
        UUID published = UUID.randomUUID(), unpublished = UUID.randomUUID(), head = UUID.randomUUID();
        admin.update("INSERT INTO finance.fee_head VALUES (?,?,'TUITION','Tuition','REVENUE')", tenant, head);
        admin.update("INSERT INTO finance.fee_structure VALUES (?,?,?,1,'INR','PUBLISHED')", tenant, published, group);
        admin.update("INSERT INTO finance.fee_structure VALUES (?,?,?,2,'INR','DRAFT')", tenant, unpublished, group);
        String action = path(application, "fee-initialization");
        var request = Map.of("branchId", branch, "expectedVersion", 4, "feeStructureId", published);
        assertStatus(403, client, base, action, firstAdmin, "fees", request);
        admin.update("""
            INSERT INTO iam.role_permission (tenant_id,role_id,permission_code)
            SELECT tenant_id,id,'finance.enrollment.initialize'
            FROM iam.role WHERE tenant_id=? AND code='INSTITUTION_ADMIN'
            """, tenant);
        assertStatus(404, client, base, action, otherTenant, "fees", request);
        UUID wrongBranch = admin.queryForObject(
            "SELECT id FROM institution.branch WHERE tenant_id=? AND code='SECOND'", UUID.class, tenant);
        assertStatus(404, client, base, action, firstAdmin, "wrong-branch",
            Map.of("branchId", wrongBranch, "expectedVersion", 4, "feeStructureId", published));
        assertStatus(404, client, base, action, firstAdmin, "fees",
            Map.of("branchId", branch, "expectedVersion", 4, "feeStructureId", unpublished));
        assertStatus(409, client, base, action, firstAdmin, "fees", request);
        assertEquals(0, admin.queryForObject("SELECT count(*) FROM finance.fee_account WHERE tenant_id=? AND enrollment_id=?",
            Integer.class, tenant, enrollment));
        assertEquals("ENROLLING", admin.queryForObject("SELECT status FROM admission.application WHERE tenant_id=? AND id=?",
            String.class, tenant, application));

        admin.update("INSERT INTO finance.installment VALUES (?,?,?,?,DATE '2029-02-01',125.2500)",
            tenant, UUID.randomUUID(), published, head);
        admin.update("INSERT INTO finance.installment VALUES (?,?,?,?,DATE '2029-03-01',225.7500)",
            tenant, UUID.randomUUID(), published, head);
        var initialized = create(200, client, base, action, firstAdmin, "fees", request);
        assertEquals("ENROLLED", initialized.required("status").asText());
        assertEquals(5, initialized.required("version").longValue());
        assertEquals(2, initialized.required("demandCount").intValue());
        verifyHomework(admin, client, base, firstAdmin, otherTenant, tenant, branch, group, enrollment);
        verifyExams(admin, client, base, firstAdmin, otherTenant, tenant, branch, group, enrollment);
        verifyAttendance(client, base, firstAdmin, otherTenant, branch, group, enrollment);
        UUID feeAccount = UUID.fromString(initialized.required("feeAccountId").asText());
        assertEquals("INR", admin.queryForObject("""
            SELECT currency FROM finance.fee_account WHERE tenant_id=? AND id=? AND enrollment_id=?
            """, String.class, tenant, feeAccount, enrollment));
        assertEquals(List.of("125.2500@2029-02-01", "225.7500@2029-03-01"), admin.queryForList("""
            SELECT amount::text||'@'||due_on::text FROM finance.demand WHERE tenant_id=? AND account_id=? ORDER BY due_on
            """, String.class, tenant, feeAccount));
        assertStatus(409, client, base, action, firstAdmin, "duplicate-fees", request);
        assertEquals(1, admin.queryForObject("""
            SELECT count(*) FROM integration.outbox WHERE tenant_id=? AND aggregate_id=?
              AND event_type='StudentEnrolled' AND aggregate_version=5
              AND payload->>'feeAccountId'=?
            """, Integer.class, tenant, application, feeAccount.toString()));
        verifyOfflineCollection(admin, client, base, firstAdmin, otherTenant, tenant, branch, wrongBranch, feeAccount, checker);
        verifyTeacherWorkspace(admin, client, base, firstAdmin, checker, tenant, branch, group, enrollment);
    }

    private static void verifyOfflineCollection(JdbcTemplate admin, HttpClient client, String base, String firstAdmin,
            String otherTenant, UUID tenant, UUID branch, UUID wrongBranch, UUID account, String checker) throws Exception {
        String action = "v1/finance/offline-collections";
        var payment = Map.of("branchId", branch, "feeAccountId", account, "cashReference", "CASH-001", "amount", "125.25");
        assertStatus(401, client, base, action, null, "cash", payment);
        assertStatus(403, client, base, action, firstAdmin, "cash", payment);
        admin.update("""
            INSERT INTO iam.role_permission (tenant_id,role_id,permission_code)
            SELECT tenant_id,id,'finance.offline_collection.record'
            FROM iam.role WHERE tenant_id=? AND code='INSTITUTION_ADMIN'
            """, tenant);
        assertStatus(404, client, base, action, otherTenant, "cash", payment);
        assertStatus(404, client, base, action, firstAdmin, "cash",
            Map.of("branchId", wrongBranch, "feeAccountId", account, "cashReference", "CASH-001", "amount", "125.25"));
        assertStatus(400, client, base, action, firstAdmin, "cash",
            Map.of("branchId", branch, "feeAccountId", account, "cashReference", "CASH-001", "amount", "125.25001"));

        var pending = create(202, client, base, action, firstAdmin, "cash", payment);
        UUID paymentId = UUID.fromString(pending.required("paymentId").asText());
        assertEquals(account.toString(), pending.required("feeAccountId").asText());
        assertEquals("PENDING", pending.required("status").asText());
        assertEquals("INR", pending.required("currency").asText());
        assertEquals("125.2500", pending.required("amount").asText());
        assertEquals(pending, assertStatus(202, client, base, action, firstAdmin, "cash",
            Map.of("branchId", branch, "feeAccountId", account, "cashReference", "CASH-001", "amount", "125.2500")));
        assertStatus(409, client, base, action, firstAdmin, "cash",
            Map.of("branchId", branch, "feeAccountId", account, "cashReference", "CASH-001", "amount", "126"));
        assertStatus(409, client, base, action, firstAdmin, "new-key", payment);
        assertEquals(1, admin.queryForObject("""
            SELECT count(*) FROM finance.payment p JOIN finance.offline_collection c
              ON c.tenant_id=p.tenant_id AND c.payment_id=p.id
            JOIN iam.membership m ON m.tenant_id=c.tenant_id AND m.id=c.recorded_by
            WHERE p.tenant_id=? AND p.id=? AND p.account_id=? AND p.status='PENDING'
              AND p.amount=125.2500 AND p.currency='INR' AND c.branch_id=? AND m.subject='invited-administrator'
            """, Integer.class, tenant, paymentId, account, branch));
        assertEquals(0, admin.queryForObject("""
            SELECT count(*) FROM finance.receipt WHERE tenant_id=? AND payment_id=?
            """, Integer.class, tenant, paymentId));
        assertEquals(0, admin.queryForObject("""
            SELECT count(*) FROM finance.allocation WHERE tenant_id=? AND payment_id=?
            """, Integer.class, tenant, paymentId));
        verifyOfflineApproval(admin, client, base, firstAdmin, otherTenant, checker, tenant, branch, wrongBranch, paymentId);
    }

    private static void verifyOfflineApproval(JdbcTemplate admin, HttpClient client, String base, String maker,
            String otherTenant, String checkerToken, UUID tenant, UUID branch, UUID wrongBranch, UUID payment)
            throws Exception {
        UUID checker = UUID.randomUUID(), checkerRole = UUID.randomUUID();
        admin.update("INSERT INTO iam.membership (tenant_id,id,issuer,subject,status) VALUES (?,?,?,'cash-checker','ACTIVE')",
            tenant, checker, "https://issuer.example.invalid");
        admin.update("INSERT INTO iam.role VALUES (?,?,'CASH_CHECKER')", tenant, checkerRole);
        admin.update("INSERT INTO iam.membership_role VALUES (?,?,?)", tenant, checker, checkerRole);
        admin.update("INSERT INTO iam.branch_grant VALUES (?,?,?),(?,?,?)", tenant, checker, branch, tenant, checker, wrongBranch);
        String action = "v1/finance/offline-collections/" + payment + "/approval";
        var request = Map.of("branchId", branch, "effectiveOn", "2029-02-01");
        assertStatus(403, client, base, action, checkerToken, "cash-approval", request);
        admin.update("INSERT INTO iam.role_permission VALUES (?,?,'finance.offline_collection.approve')", tenant, checkerRole);
        admin.update("""
            INSERT INTO iam.role_permission (tenant_id,role_id,permission_code)
            SELECT tenant_id,id,'finance.offline_collection.approve' FROM iam.role
            WHERE tenant_id=? AND code='INSTITUTION_ADMIN'
            """, tenant);
        assertStatus(403, client, base, action, maker, "cash-approval", request);
        assertStatus(404, client, base, action, otherTenant, "cash-approval", request);
        assertStatus(404, client, base, action, checkerToken, "cash-approval",
            Map.of("branchId", wrongBranch, "effectiveOn", "2029-02-01"));
        assertStatus(409, client, base, action, checkerToken, "cash-approval", request);
        assertEquals("PENDING", admin.queryForObject("SELECT status FROM finance.payment WHERE tenant_id=? AND id=?",
            String.class, tenant, payment));

        UUID cash = UUID.randomUUID(), liabilities = UUID.randomUUID();
        admin.update("""
            INSERT INTO finance.ledger_account VALUES (?,?,'CASH','Cash','ASSET','INR'),
                (?,?,'UNAPPLIED','Unapplied collections','LIABILITY','INR')
            """, tenant, cash, tenant, liabilities);
        applyLedgerMapping(admin, tenant, branch, "UNAPPLIED", List.of());

        // A late failure must roll back settlement, both journal lines, the receipt counter and the retry record.
        admin.execute("REVOKE INSERT (tenant_id,id,payment_id,receipt_no) ON finance.receipt FROM etutor_offline_cash_poster");
        try {
            assertStatus(403, client, base, action, checkerToken, "cash-approval", request);
            assertEquals("PENDING", admin.queryForObject("SELECT status FROM finance.payment WHERE tenant_id=? AND id=?",
                String.class, tenant, payment));
            assertEquals(0, admin.queryForObject("SELECT count(*) FROM finance.journal WHERE tenant_id=? AND reference=?",
                Integer.class, tenant, "offline-cash:" + payment));
            assertEquals(0, admin.queryForObject(
                "SELECT count(*) FROM finance.offline_cash_receipt_counter WHERE tenant_id=?", Integer.class, tenant));
        } finally {
            admin.execute("GRANT INSERT (tenant_id,id,payment_id,receipt_no) ON finance.receipt TO etutor_offline_cash_poster");
        }
        var settled = create(200, client, base, action, checkerToken, "cash-approval", request);
        UUID journal = UUID.fromString(settled.required("journalId").asText());
        UUID receipt = UUID.fromString(settled.required("receiptId").asText());
        assertEquals("SETTLED", settled.required("status").asText());
        assertEquals("OFFLINE-CASH-1", settled.required("receiptNumber").asText());
        assertEquals("125.2500", settled.required("amount").asText());
        assertStatus(409, client, base, action, checkerToken, "another-key", request);
        assertEquals(List.of(cash + "=125.2500/0.0000", liabilities + "=0.0000/125.2500"), admin.queryForList("""
            SELECT account_id::text||'='||debit::text||'/'||credit::text FROM finance.journal_line
            WHERE tenant_id=? AND journal_id=? ORDER BY line_no
            """, String.class, tenant, journal));
        assertEquals(1, admin.queryForObject("""
            SELECT count(*) FROM finance.offline_collection c
            JOIN finance.payment p ON p.tenant_id=c.tenant_id AND p.id=c.payment_id
            JOIN finance.journal j ON j.tenant_id=c.tenant_id AND j.id=c.journal_id
            JOIN finance.receipt r ON r.tenant_id=p.tenant_id AND r.payment_id=p.id
            WHERE c.tenant_id=? AND p.id=? AND c.approved_by=? AND c.approved_by<>c.recorded_by
              AND p.status='SETTLED' AND j.status='POSTED' AND j.posted_by=c.approved_by AND j.created_by=c.recorded_by
              AND j.effective_on=DATE '2029-02-01' AND r.id=?
            """, Integer.class, tenant, payment, checker, receipt));
        assertEquals(1, admin.queryForObject("""
            SELECT count(*) FROM integration.outbox WHERE tenant_id=? AND aggregate_id=? AND event_type='PaymentPosted'
            """, Integer.class, tenant, payment));
        assertEquals(0, admin.queryForObject("SELECT count(*) FROM finance.allocation WHERE tenant_id=? AND payment_id=?",
            Integer.class, tenant, payment));
        verifyCashAllocation(admin, client, base, maker, otherTenant, checkerToken, tenant, branch, wrongBranch,
            payment, liabilities, checker, checkerRole);
    }

    private static void verifyCashAllocation(JdbcTemplate admin, HttpClient client, String base, String maker,
            String otherTenant, String checkerToken, UUID tenant, UUID branch, UUID wrongBranch, UUID payment,
            UUID originalLiability, UUID checker, UUID checkerRole) throws Exception {
        String allocate = "v1/finance/offline-collections/" + payment + "/allocation-requests";
        List<UUID> demands = admin.queryForList("""
            SELECT d.id FROM finance.demand d JOIN finance.payment p
              ON p.tenant_id=d.tenant_id AND p.account_id=d.account_id
            WHERE p.tenant_id=? AND p.id=? ORDER BY d.due_on
            """, UUID.class, tenant, payment);
        var request = Map.of("branchId", branch, "demandId", demands.getFirst(), "amount", "125.25",
            "effectiveOn", "2029-02-02");
        assertStatus(401, client, base, allocate, null, "allocation", request);
        assertStatus(403, client, base, allocate, maker, "allocation", request);
        admin.update("""
            INSERT INTO iam.role_permission (tenant_id,role_id,permission_code)
            SELECT r.tenant_id,r.id,p.code FROM iam.role r
            CROSS JOIN (VALUES ('finance.offline_collection.allocate'),('finance.offline_collection.approve_allocation')) p(code)
            WHERE r.tenant_id=? AND r.code='INSTITUTION_ADMIN'
            """, tenant);
        assertStatus(404, client, base, allocate, otherTenant, "allocation", request);
        assertStatus(404, client, base, allocate, maker, "allocation", Map.of(
            "branchId", wrongBranch, "demandId", demands.getFirst(), "amount", "125.25", "effectiveOn", "2029-02-02"));
        assertStatus(404, client, base, allocate, maker, "allocation", Map.of(
            "branchId", branch, "demandId", UUID.randomUUID(), "amount", "125.25", "effectiveOn", "2029-02-02"));
        assertStatus(409, client, base, allocate, maker, "allocation", Map.of(
            "branchId", branch, "demandId", demands.getFirst(), "amount", "125.2501", "effectiveOn", "2029-02-02"));
        assertStatus(409, client, base, allocate, maker, "allocation", Map.of(
            "branchId", branch, "demandId", demands.getFirst(), "amount", "125.25", "effectiveOn", "2029-01-31"));
        var pending = create(202, client, base, allocate, maker, "allocation", request);
        assertEquals("PENDING", pending.required("status").asText());
        assertEquals("125.2500", pending.required("amount").asText());
        assertEquals(pending, assertStatus(202, client, base, allocate, maker, "allocation", Map.of(
            "branchId", branch, "demandId", demands.getFirst(), "amount", "125.2500", "effectiveOn", "2029-02-02")));
        assertStatus(409, client, base, allocate, maker, "allocation", Map.of(
            "branchId", branch, "demandId", demands.getFirst(), "amount", "125.24", "effectiveOn", "2029-02-02"));

        var secondPending = create(202, client, base, allocate, maker, "allocation-2", Map.of(
            "branchId", branch, "demandId", demands.getLast(), "amount", "125.25", "effectiveOn", "2029-02-02"));
        String approval = "v1/finance/offline-collections/allocation-requests/";
        String firstApproval = approval + pending.required("requestId").asText() + "/approval";
        String secondApproval = approval + secondPending.required("requestId").asText() + "/approval";
        var approvalBody = Map.of("branchId", branch);
        String queue = base + "v1/finance/offline-collections/allocation-requests?branchId=" + branch;
        UUID statementAccount = admin.queryForObject(
            "SELECT account_id FROM finance.payment WHERE tenant_id=? AND id=?", UUID.class, tenant, payment);
        String statementUrl = base + "v1/finance/fee-statement?feeAccountId=" + statementAccount + "&branchId=";
        String statement = statementUrl + branch;
        readQueue(401, client, statement, null);
        readQueue(403, client, statement, checkerToken);
        readQueue(401, client, queue, null);
        readQueue(403, client, queue, checkerToken);
        assertStatus(403, client, base, firstApproval, checkerToken, "first-allocation-approval", approvalBody);
        admin.update("INSERT INTO iam.role_permission VALUES (?,?,'finance.offline_collection.approve_allocation')",
            tenant, checkerRole);
        readQueue(404, client, statement, otherTenant);
        readQueue(404, client, statementUrl + wrongBranch, checkerToken);
        readQueue(400, client, statement + "&afterPaymentId=invalid", checkerToken);
        readQueue(404, client, statement + "&afterPaymentId=" + UUID.randomUUID(), checkerToken);
        var beforePosting = readQueue(200, client, statement, checkerToken);
        assertEquals(2, beforePosting.required("demands").size());
        assertEquals(payment.toString(), beforePosting.required("payments").get(0).required("paymentId").asText());
        assertTrue(beforePosting.required("payments").get(0).required("receiptNumber").isTextual());
        readQueue(404, client, queue, otherTenant);
        assertTrue(readQueue(200, client, queue, maker).required("items").isEmpty(), "Maker cannot review own requests");
        var reviewerQueue = base + "v1/finance/offline-collections/allocation-requests?branchId=";
        readQueue(404, client, reviewerQueue + UUID.randomUUID(), checkerToken);
        assertTrue(readQueue(200, client, reviewerQueue + wrongBranch, checkerToken).required("items").isEmpty());
        readQueue(400, client, queue + "&limit=101", checkerToken);
        readQueue(400, client, queue + "&afterRequestId=" + UUID.randomUUID(), checkerToken);
        var firstPage = readQueue(200, client, queue + "&limit=1", checkerToken);
        assertEquals(1, firstPage.required("items").size());
        var firstItem = firstPage.required("items").get(0);
        assertEquals(pending.required("requestId"), firstItem.required("requestId"));
        assertEquals("125.2500", firstItem.required("amount").asText());
        assertEquals("2029-02-02", firstItem.required("effectiveOn").asText());
        var cursor = firstPage.required("nextCursor");
        var secondPage = readQueue(200, client, queue + "&limit=1&afterRequestedAt="
            + java.net.URLEncoder.encode(cursor.required("requestedAt").asText(), java.nio.charset.StandardCharsets.UTF_8)
            + "&afterRequestId=" + cursor.required("requestId").asText(), checkerToken);
        assertEquals(1, secondPage.required("items").size());
        assertEquals(secondPending.required("requestId"), secondPage.required("items").get(0).required("requestId"));
        assertTrue(secondPage.required("nextCursor").isNull());
        assertStatus(403, client, base, firstApproval, maker, "first-allocation-approval", approvalBody);
        assertStatus(404, client, base, firstApproval, otherTenant, "first-allocation-approval", approvalBody);
        assertStatus(404, client, base, firstApproval, checkerToken, "first-allocation-approval", Map.of("branchId", wrongBranch));
        assertStatus(409, client, base, firstApproval, checkerToken, "first-allocation-approval", approvalBody);
        assertEquals(0, admin.queryForObject("SELECT count(*) FROM finance.allocation WHERE tenant_id=? AND payment_id=?",
            Integer.class, tenant, payment));

        UUID revenue = UUID.randomUUID(), newLiability = UUID.randomUUID();
        admin.update("""
            INSERT INTO finance.ledger_account VALUES (?,?,'TUITION','Tuition','REVENUE','INR'),
                (?,?,'NEW-UNAPPLIED','New unapplied collections','LIABILITY','INR')
            """, tenant, revenue, tenant, newLiability);
        admin.update("INSERT INTO finance.fee_head VALUES (?,?,'DEPOSIT','Deposit','DEPOSIT')", tenant, UUID.randomUUID());
        UUID deposit = UUID.randomUUID();
        admin.update("INSERT INTO finance.ledger_account VALUES (?,?,'DEPOSITS','Deposits','LIABILITY','INR')", tenant, deposit);
        var tuitionMapping = Map.of("feeHeadCode", "TUITION", "ledgerAccountCode", "TUITION");
        var depositMapping = Map.of("feeHeadCode", "DEPOSIT", "ledgerAccountCode", "DEPOSITS");
        var invalidDeposit = Map.of("feeHeadCode", "DEPOSIT", "ledgerAccountCode", "UNAPPLIED");
        assertEquals("22023", assertThrows(SQLException.class,
            () -> applyLedgerMapping(admin, tenant, wrongBranch, "UNAPPLIED", List.of(tuitionMapping, invalidDeposit))).getSQLState());
        assertEquals(0, admin.queryForObject("""
            SELECT count(*) FROM finance.offline_cash_posting_config WHERE tenant_id=? AND branch_id=?
            """, Integer.class, tenant, wrongBranch));
        assertEquals(0, admin.queryForObject("""
            SELECT count(*) FROM finance.offline_cash_allocation_config WHERE tenant_id=? AND branch_id=?
            """, Integer.class, tenant, wrongBranch));
        assertStatus(409, client, base, firstApproval, checkerToken, "first-allocation-approval", approvalBody);
        assertEquals("23505", assertThrows(SQLException.class,
            () -> applyLedgerMapping(admin, tenant, branch, "NEW-UNAPPLIED", List.of(tuitionMapping))).getSQLState());
        applyLedgerMapping(admin, tenant, branch, "UNAPPLIED", List.of(tuitionMapping, depositMapping));
        applyLedgerMapping(admin, tenant, branch, "UNAPPLIED", List.of(tuitionMapping, depositMapping));
        assertEquals(2, admin.queryForObject("""
            SELECT count(*) FROM finance.offline_cash_allocation_config WHERE tenant_id=? AND branch_id=?
              AND ledger_account_id IN (?,?)
            """, Integer.class, tenant, branch, revenue, deposit));

        // Existing payments must retain their original liability even after a separately authorized rotation.
        admin.update("UPDATE finance.offline_cash_posting_config SET unapplied_account_id=? WHERE tenant_id=? AND branch_id=?",
            newLiability, tenant, branch);

        admin.execute("""
            REVOKE INSERT (tenant_id,journal_id,line_no,account_id,currency,debit,credit)
            ON finance.journal_line FROM etutor_cash_allocator
            """);
        try {
            assertStatus(403, client, base, firstApproval, checkerToken, "first-allocation-approval", approvalBody);
            assertEquals(0, admin.queryForObject("SELECT count(*) FROM finance.allocation WHERE tenant_id=? AND payment_id=?",
                Integer.class, tenant, payment));
        } finally {
            admin.execute("""
                GRANT INSERT (tenant_id,journal_id,line_no,account_id,currency,debit,credit)
                ON finance.journal_line TO etutor_cash_allocator
                """);
        }

        HttpResponse<String> firstResult;
        HttpResponse<String> secondResult;
        try (var blocker = java.util.Objects.requireNonNull(admin.getDataSource()).getConnection()) {
            blocker.setAutoCommit(false);
            try (var lock = blocker.prepareStatement("""
                SELECT f.id FROM finance.fee_account f JOIN finance.payment p
                  ON p.tenant_id=f.tenant_id AND p.account_id=f.id
                WHERE p.tenant_id=? AND p.id=? FOR UPDATE OF f
                """)) {
                lock.setObject(1, tenant);
                lock.setObject(2, payment);
                lock.executeQuery().close();
            }
            var first = client.sendAsync(allocationApproval(base, firstApproval, checkerToken, "first-allocation-approval", approvalBody),
                HttpResponse.BodyHandlers.ofString());
            var second = client.sendAsync(allocationApproval(base, secondApproval, checkerToken, "second-allocation-approval", approvalBody),
                HttpResponse.BodyHandlers.ofString());
            awaitBothBlocked(admin, "finance.approve_offline_cash_allocation");
            blocker.commit();
            firstResult = first.get(25, TimeUnit.SECONDS);
            secondResult = second.get(25, TimeUnit.SECONDS);
        }
        assertEquals(List.of(200, 409), java.util.stream.Stream.of(firstResult.statusCode(), secondResult.statusCode()).sorted().toList(),
            () -> firstResult.body() + " / " + secondResult.body());
        boolean firstWon = firstResult.statusCode() == 200;
        String winningPath = firstWon ? firstApproval : secondApproval;
        String winningKey = firstWon ? "first-allocation-approval" : "second-allocation-approval";
        var posted = JSON.readTree((firstWon ? firstResult : secondResult).body());
        var remaining = readQueue(200, client, queue, checkerToken).required("items");
        assertEquals(1, remaining.size());
        assertEquals((firstWon ? secondPending : pending).required("requestId"), remaining.get(0).required("requestId"));
        assertEquals(posted, assertStatus(200, client, base, winningPath, checkerToken, winningKey, approvalBody));
        assertStatus(409, client, base, winningPath, checkerToken, "repeat-approved-allocation", approvalBody);

        UUID journal = UUID.fromString(posted.required("journalId").asText());
        UUID demand = firstWon ? demands.getFirst() : demands.getLast();
        var afterPosting = readQueue(200, client, statement, checkerToken);
        assertEquals("125.2500", afterPosting.required("allocated").asText());
        assertEquals(new java.math.BigDecimal(beforePosting.required("outstanding").asText())
            .subtract(new java.math.BigDecimal("125.2500")).toPlainString(), afterPosting.required("outstanding").asText());
        verifyRelief(admin, client, base, maker, checkerToken, tenant, branch, checkerRole, statementAccount,
            firstWon ? demands.getLast() : demands.getFirst(), statement, firstWon ? "22.5750" : "12.5250");
        assertEquals("POSTED", posted.required("status").asText());
        assertEquals(demand.toString(), posted.required("demandId").asText());
        assertEquals(List.of(originalLiability + "=125.2500/0.0000", revenue + "=0.0000/125.2500"), admin.queryForList("""
            SELECT account_id::text||'='||debit::text||'/'||credit::text FROM finance.journal_line
            WHERE tenant_id=? AND journal_id=? ORDER BY line_no
            """, String.class, tenant, journal));
        assertEquals(1, admin.queryForObject("""
            SELECT count(*) FROM finance.allocation a
            JOIN finance.offline_cash_allocation_request r
              ON r.tenant_id=a.tenant_id AND r.payment_id=a.payment_id AND r.demand_id=a.demand_id
            JOIN finance.journal j ON j.tenant_id=r.tenant_id AND j.id=r.journal_id
            WHERE a.tenant_id=? AND a.payment_id=? AND a.demand_id=? AND a.amount=125.2500
              AND j.id=? AND j.status='POSTED' AND j.posted_by=? AND j.created_by=r.requested_by
              AND j.effective_on=DATE '2029-02-02' AND r.approved_by=j.posted_by
            """, Integer.class, tenant, payment, demand, journal, checker));
        assertEquals(1, admin.queryForObject("SELECT count(*) FROM finance.allocation WHERE tenant_id=? AND payment_id=?",
            Integer.class, tenant, payment));
        assertEquals(1, admin.queryForObject("SELECT count(*) FROM finance.receipt WHERE tenant_id=? AND payment_id=?",
            Integer.class, tenant, payment));
    }

    private static void applyLedgerMapping(JdbcTemplate admin, UUID tenant, UUID branch, String unapplied,
            List<Map<String, String>> allocations) throws Exception {
        var slug = admin.queryForObject("SELECT slug FROM platform.tenant WHERE id=?", String.class, tenant);
        var branchCode = admin.queryForObject("SELECT code FROM institution.branch WHERE tenant_id=? AND id=?",
            String.class, tenant, branch);
        var mapping = Map.of("tenantSlug", slug, "branchCode", branchCode, "currency", "INR",
            "cashAccountCode", "CASH", "unappliedAccountCode", unapplied, "allocations", allocations);
        var resource = new ClassPathResource("db/finance/offline-cash-ledger.sql");
        try (var connection = java.util.Objects.requireNonNull(admin.getDataSource()).getConnection();
             var settings = connection.prepareStatement("SELECT set_config('etutor.offline_cash_ledger', ?, false)");
             var action = connection.createStatement()) {
            settings.setString(1, JSON.writeValueAsString(mapping));
            settings.execute();
            action.execute(resource.getContentAsString(StandardCharsets.UTF_8));
        }
    }

    private static JsonNode readQueue(int status, HttpClient client, String url, String bearer) throws Exception {
        var request = HttpRequest.newBuilder(URI.create(url)).timeout(Duration.ofSeconds(20)).GET();
        if (bearer != null) {
            request.header("Authorization", "Bearer " + bearer);
        }
        var response = client.send(request.build(), HttpResponse.BodyHandlers.ofString());
        assertEquals(status, response.statusCode(), response::body);
        if (status == 200) {
            assertEquals("no-store", response.headers().firstValue("Cache-Control").orElse(""));
        }
        return JSON.readTree(response.body());
    }

    private static HttpRequest allocationApproval(String base, String action, String bearer, String key, Map<String, ?> body)
            throws Exception {
        return HttpRequest.newBuilder(URI.create(base + action)).timeout(Duration.ofSeconds(40))
            .header("Authorization", "Bearer " + bearer).header("Content-Type", "application/json")
            .header("Idempotency-Key", key).POST(HttpRequest.BodyPublishers.ofString(JSON.writeValueAsString(body)))
            .build();
    }

    private static String path(UUID application, String action) {
        return APPLICATIONS + "/" + application + "/" + action;
    }

    private static HttpRequest reserveRequest(String base, UUID application, String bearer, Map<String, ?> body)
            throws Exception {
        return HttpRequest.newBuilder(URI.create(base + path(application, "seat-reservation"))).timeout(Duration.ofSeconds(40))
            .header("Authorization", "Bearer " + bearer).header("Content-Type", "application/json")
            .header("Idempotency-Key", "race-" + application).POST(HttpRequest.BodyPublishers.ofString(JSON.writeValueAsString(body)))
            .build();
    }

    private static void awaitBothBlocked(JdbcTemplate admin, String function) throws InterruptedException {
        long until = System.nanoTime() + TimeUnit.SECONDS.toNanos(15);
        while (System.nanoTime() < until) {
            int blocked = admin.queryForObject("""
                SELECT count(*) FROM pg_stat_activity
                WHERE wait_event_type='Lock' AND query LIKE ?
                """, Integer.class, "%" + function + "%");
            if (blocked == 2) {
                return;
            }
            Thread.sleep(30);
        }
        fail("Both HTTP requests must overlap while waiting on the same database lock");
    }
}
