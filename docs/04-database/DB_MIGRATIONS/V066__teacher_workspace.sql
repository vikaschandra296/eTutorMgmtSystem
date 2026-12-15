CREATE TABLE academic.teacher_account (
    tenant_id uuid NOT NULL, branch_id uuid NOT NULL, teacher_id uuid NOT NULL, member_id uuid NOT NULL,
    PRIMARY KEY (tenant_id,branch_id,teacher_id),
    UNIQUE (tenant_id,branch_id,member_id),
    FOREIGN KEY (tenant_id,branch_id,teacher_id) REFERENCES academic.teacher_profile(tenant_id,branch_id,id),
    FOREIGN KEY (tenant_id,member_id) REFERENCES iam.membership(tenant_id,id)
);
ALTER TABLE academic.teacher_account ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.teacher_account FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON academic.teacher_account
    USING (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid)
    WITH CHECK (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid);

CREATE ROLE etutor_teacher_workspace NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA academic TO etutor_teacher_workspace;
GRANT USAGE ON SCHEMA iam, platform TO etutor_teacher_workspace;
GRANT EXECUTE ON FUNCTION platform.active_runtime_tenant() TO etutor_teacher_workspace;
GRANT SELECT (tenant_id,id,issuer,subject,status) ON iam.membership TO etutor_teacher_workspace;
GRANT SELECT (tenant_id,role_id,membership_id) ON iam.membership_role TO etutor_teacher_workspace;
GRANT SELECT (tenant_id,role_id,permission_code) ON iam.role_permission TO etutor_teacher_workspace;
GRANT SELECT (tenant_id,branch_id,membership_id) ON iam.branch_grant TO etutor_teacher_workspace;
GRANT SELECT (tenant_id,id,branch_id,year_id,code) ON academic.learning_group TO etutor_teacher_workspace;
GRANT SELECT (tenant_id,id,code,starts_on,ends_on) ON academic.academic_year TO etutor_teacher_workspace;
GRANT SELECT ON academic.teacher_account TO etutor_teacher_workspace;
GRANT SELECT (tenant_id,branch_id,id,display_name,active) ON academic.teacher_profile TO etutor_teacher_workspace;
GRANT SELECT (tenant_id,branch_id,id,teacher_id,group_id,subject_name) ON academic.teaching_assignment TO etutor_teacher_workspace;
GRANT SELECT (tenant_id,branch_id,assignment_id,weekday,starts_at,ends_at,room) ON academic.weekly_period TO etutor_teacher_workspace;
GRANT SELECT (tenant_id,branch_id,id,group_id,subject) ON academic.exam,academic.homework TO etutor_teacher_workspace;

CREATE FUNCTION academic.teaching_permission(member uuid, permission text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT EXISTS (
        SELECT 1 FROM iam.membership m JOIN iam.membership_role mr ON mr.tenant_id=m.tenant_id AND mr.membership_id=m.id
        JOIN iam.role_permission rp ON rp.tenant_id=mr.tenant_id AND rp.role_id=mr.role_id
        WHERE m.tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid
          AND m.id=member AND m.status='ACTIVE' AND rp.permission_code=permission AND platform.active_runtime_tenant()
    );
$$;

CREATE FUNCTION academic.teacher_scope(member uuid,site uuid,classroom uuid,course text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
    SELECT academic.teaching_permission(member,'academic.teacher.work') AND EXISTS (
        SELECT 1 FROM academic.teacher_account l
        JOIN iam.branch_grant b ON b.tenant_id=l.tenant_id AND b.branch_id=l.branch_id AND b.membership_id=l.member_id
        JOIN academic.teacher_profile t ON t.tenant_id=l.tenant_id AND t.branch_id=l.branch_id AND t.id=l.teacher_id
        JOIN academic.teaching_assignment a ON a.tenant_id=t.tenant_id AND a.branch_id=t.branch_id AND a.teacher_id=t.id
        WHERE l.tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid
          AND l.member_id=member AND l.branch_id=site AND t.active AND a.group_id=classroom
          AND (course IS NULL OR lower(a.subject_name)=lower(course))
    );
$$;

CREATE FUNCTION academic.teaching_command(member uuid,site uuid,domain text,op text,target uuid,proposed jsonb)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    school uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    admin_permission text := CASE domain WHEN 'attendance' THEN 'admission.application.enroll'
        WHEN 'exam' THEN 'academic.exam.manage' WHEN 'homework' THEN 'academic.homework.manage' END;
    classroom uuid;
    course text;
BEGIN
    IF admin_permission IS NULL OR NOT EXISTS (SELECT 1 FROM iam.branch_grant b
        WHERE b.tenant_id=school AND b.membership_id=member AND b.branch_id=site) THEN RETURN false; END IF;
    IF academic.teaching_permission(member,admin_permission) THEN RETURN true; END IF;
    IF domain='attendance' AND op='MARK' THEN
        RETURN academic.teacher_scope(member,site,target,NULL);
    ELSIF domain='exam' AND op='MARK' THEN
        SELECT x.group_id,x.subject INTO classroom,course FROM academic.exam x
        WHERE x.tenant_id=school AND x.branch_id=site AND x.id=target;
    ELSIF domain='homework' AND op IN ('CREATE','EDIT','PUBLISH','COMPLETE') THEN
        IF op IN ('CREATE','EDIT') AND NOT academic.teacher_scope(member,site,
            (proposed->>'groupId')::uuid,proposed->>'subject') THEN RETURN false; END IF;
        IF op='CREATE' THEN RETURN true; END IF;
        SELECT h.group_id,h.subject INTO classroom,course FROM academic.homework h
        WHERE h.tenant_id=school AND h.branch_id=site AND h.id=target;
    ELSE
        RETURN false;
    END IF;
    RETURN academic.teacher_scope(member,site,classroom,course);
END;
$$;

CREATE FUNCTION academic.teacher_workspace(actor_issuer text,actor_subject text,target_branch uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE school uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    viewer uuid; teacher uuid; teacher_name text;
BEGIN
    SELECT m.id INTO viewer FROM iam.membership m WHERE m.tenant_id=school AND m.issuer=actor_issuer
        AND m.subject=actor_subject AND m.status='ACTIVE';
    IF NOT academic.teaching_permission(viewer,'academic.teacher.work')
    THEN RAISE EXCEPTION 'Teacher permission required' USING ERRCODE='42501'; END IF;
    SELECT t.id,t.display_name INTO teacher,teacher_name FROM academic.teacher_account l
    JOIN academic.teacher_profile t ON t.tenant_id=l.tenant_id AND t.branch_id=l.branch_id AND t.id=l.teacher_id
    JOIN iam.branch_grant b ON b.tenant_id=l.tenant_id AND b.branch_id=l.branch_id AND b.membership_id=l.member_id
    WHERE l.tenant_id=school AND l.branch_id=target_branch AND l.member_id=viewer AND t.active;
    IF NOT FOUND THEN RAISE EXCEPTION 'Teacher or branch unavailable' USING ERRCODE='23503'; END IF;
    RETURN jsonb_build_object('name',teacher_name,
        'classes',coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.year,x.code,x.id) FROM (
            SELECT DISTINCT g.id,g.code,y.code AS year
            FROM academic.teaching_assignment a
            JOIN academic.learning_group g ON g.tenant_id=a.tenant_id AND g.id=a.group_id
            JOIN academic.academic_year y ON y.tenant_id=g.tenant_id AND y.id=g.year_id
            WHERE a.tenant_id=school AND a.branch_id=target_branch AND a.teacher_id=teacher) x),'[]'::jsonb),
        'periods',coalesce((SELECT jsonb_agg(jsonb_build_object('day',p.weekday,'start',to_char(p.starts_at,'HH24:MI'),
            'end',to_char(p.ends_at,'HH24:MI'),'room',p.room,'subject',a.subject_name,'class',g.code,'year',y.code)
            ORDER BY p.weekday,p.starts_at,g.code)
            FROM academic.weekly_period p JOIN academic.teaching_assignment a
              ON a.tenant_id=p.tenant_id AND a.branch_id=p.branch_id AND a.id=p.assignment_id
            JOIN academic.learning_group g ON g.tenant_id=a.tenant_id AND g.id=a.group_id
            JOIN academic.academic_year y ON y.tenant_id=g.tenant_id AND y.id=g.year_id
            WHERE p.tenant_id=school AND p.branch_id=target_branch AND a.teacher_id=teacher),'[]'::jsonb));
END;
$$;

ALTER FUNCTION academic.teaching_permission(uuid,text) OWNER TO etutor_teacher_workspace;
REVOKE ALL ON FUNCTION academic.teaching_permission(uuid,text) FROM PUBLIC;
ALTER FUNCTION academic.teacher_scope(uuid,uuid,uuid,text) OWNER TO etutor_teacher_workspace;
REVOKE ALL ON FUNCTION academic.teacher_scope(uuid,uuid,uuid,text) FROM PUBLIC;
ALTER FUNCTION academic.teaching_command(uuid,uuid,text,text,uuid,jsonb) OWNER TO etutor_teacher_workspace;
REVOKE ALL ON FUNCTION academic.teaching_command(uuid,uuid,text,text,uuid,jsonb) FROM PUBLIC;
ALTER FUNCTION academic.teacher_workspace(text,text,uuid) OWNER TO etutor_teacher_workspace;
REVOKE ALL ON FUNCTION academic.teacher_workspace(text,text,uuid) FROM PUBLIC;
REVOKE CREATE ON SCHEMA academic FROM etutor_teacher_workspace;
GRANT USAGE ON SCHEMA academic TO etutor_attendance_manager;
GRANT EXECUTE ON FUNCTION academic.teaching_permission(uuid,text),academic.teacher_scope(uuid,uuid,uuid,text)
    TO etutor_exam_manager,etutor_homework_manager;
GRANT EXECUTE ON FUNCTION academic.teaching_command(uuid,uuid,text,text,uuid,jsonb)
    TO etutor_exam_manager,etutor_homework_manager,etutor_attendance_manager;

CREATE OR REPLACE FUNCTION student.attendance_register(actor_issuer text,actor_subject text,target_branch uuid,
    target_group uuid,target_day date) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    tenant uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    reviewer uuid;
BEGIN
    SELECT m.id INTO reviewer FROM iam.membership m
    WHERE m.tenant_id=tenant AND m.issuer=actor_issuer AND m.subject=actor_subject AND m.status='ACTIVE'
      AND platform.active_runtime_tenant()
      AND EXISTS (
          SELECT 1 FROM iam.membership_role mr JOIN iam.role_permission rp
            ON rp.tenant_id=mr.tenant_id AND rp.role_id=mr.role_id
          WHERE mr.tenant_id=m.tenant_id AND mr.membership_id=m.id
            AND rp.permission_code IN ('admission.application.enroll','academic.teacher.work')
      );
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Enrollment permission required' USING ERRCODE='42501';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM iam.branch_grant b
        WHERE b.tenant_id=tenant AND b.membership_id=reviewer AND b.branch_id=target_branch
    ) THEN
        RAISE EXCEPTION 'Branch unavailable' USING ERRCODE='23503';
    END IF;


    IF NOT EXISTS (SELECT 1 FROM academic.learning_group g
        WHERE g.tenant_id=tenant AND g.branch_id=target_branch AND g.id=target_group)
    THEN RAISE EXCEPTION 'Group unavailable' USING ERRCODE='23503'; END IF;

    IF NOT academic.teaching_command(reviewer,target_branch,'attendance','MARK',target_group,NULL)
    THEN RAISE EXCEPTION 'Class unavailable' USING ERRCODE='23503'; END IF;
    RETURN (
        WITH roster AS (
            SELECT e.id,p.student_no,p.legal_name,
                (e.status='ACTIVE' AND e.starts_on<=target_day) AS eligible,
                max(m.mark) FILTER (WHERE m.day_on=target_day) AS current_mark,
                max(m.revision) FILTER (WHERE m.day_on=target_day) AS current_revision,
                count(*) FILTER (WHERE m.mark='PRESENT') AS present_count,
                count(*) FILTER (WHERE m.mark='LATE') AS late_count,
                count(*) FILTER (WHERE m.mark='EXCUSED') AS excused_count,
                jsonb_agg(m.day_on ORDER BY m.day_on) FILTER (WHERE m.mark='ABSENT') AS absences
            FROM student.enrollment e
            JOIN student.person p ON p.tenant_id=e.tenant_id AND p.id=e.student_id
            LEFT JOIN student.daily_mark m ON m.tenant_id=e.tenant_id AND m.enrollment_id=e.id
                AND m.day_on>=date_trunc('month',target_day::timestamp)::date
                AND m.day_on<(date_trunc('month',target_day::timestamp)+interval '1 month')::date
            WHERE e.tenant_id=tenant AND e.group_id=target_group
              AND e.starts_on<(date_trunc('month',target_day::timestamp)+interval '1 month')::date
            GROUP BY e.id,p.student_no,p.legal_name,e.status,e.starts_on
            HAVING e.status='ACTIVE' OR count(m.day_on)>0
        )
        SELECT coalesce(jsonb_agg(jsonb_build_object(
            'enrollmentId',id,'studentNo',student_no,'name',legal_name,'eligible',eligible,
            'mark',current_mark,'revision',coalesce(current_revision,0),
            'present',present_count,'late',late_count,'excused',excused_count,
            'absenceDates',coalesce(absences,'[]'::jsonb)
        ) ORDER BY legal_name,student_no,id),'[]'::jsonb) FROM roster
    );
END;
$$;

CREATE OR REPLACE FUNCTION student.mark_attendance(member_id uuid,target_branch uuid,target_group uuid,
    target_day date,marks jsonb) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    tenant uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    item record;
    saved integer := 0;
BEGIN
    IF NOT academic.teaching_command(member_id,target_branch,'attendance','MARK',target_group,NULL)
    THEN RAISE EXCEPTION 'Class unavailable' USING ERRCODE='23503'; END IF;
    IF jsonb_array_length(marks) NOT BETWEEN 1 AND 1000 OR
       (SELECT count(DISTINCT x."enrollmentId") FROM jsonb_to_recordset(marks) x("enrollmentId" uuid))<>jsonb_array_length(marks)
    THEN RAISE EXCEPTION 'Invalid batch' USING ERRCODE='22023'; END IF;

    -- Lock existing marks in a stable order. Any failed row rolls back the batch.
    FOR item IN SELECT * FROM jsonb_to_recordset(marks) x("enrollmentId" uuid,mark text,revision bigint)
        ORDER BY x."enrollmentId"
    LOOP
        IF NOT EXISTS (
            SELECT 1 FROM student.enrollment e
            JOIN academic.learning_group g ON g.tenant_id=e.tenant_id AND g.id=e.group_id
            WHERE e.tenant_id=tenant AND e.id=item."enrollmentId" AND g.id=target_group
              AND g.branch_id=target_branch AND e.status='ACTIVE' AND e.starts_on<=target_day
        ) THEN RAISE EXCEPTION 'Enrollment unavailable' USING ERRCODE='23503'; END IF;
        IF item.revision=0 THEN
            INSERT INTO student.daily_mark(tenant_id,enrollment_id,day_on,mark,marked_by)
            VALUES(tenant,item."enrollmentId",target_day,item.mark,member_id);
        ELSE
            UPDATE student.daily_mark m SET mark=item.mark,revision=m.revision+1,
                marked_by=member_id,marked_at=clock_timestamp()
            WHERE m.tenant_id=tenant AND m.enrollment_id=item."enrollmentId"
              AND m.day_on=target_day AND m.revision=item.revision;
            IF NOT FOUND THEN RAISE EXCEPTION 'Stale attendance' USING ERRCODE='23505'; END IF;
        END IF;
        saved := saved+1;
    END LOOP;
    RETURN saved;
END;
$$;

CREATE OR REPLACE FUNCTION academic.exam_register(actor_issuer text,actor_subject text,target_branch uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    tenant uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    reviewer uuid;
    manager boolean;
BEGIN
    SELECT m.id INTO reviewer FROM iam.membership m
    WHERE m.tenant_id=tenant AND m.issuer=actor_issuer AND m.subject=actor_subject AND m.status='ACTIVE'
      AND platform.active_runtime_tenant()
      AND EXISTS (
          SELECT 1 FROM iam.membership_role mr JOIN iam.role_permission rp
            ON rp.tenant_id=mr.tenant_id AND rp.role_id=mr.role_id
          WHERE mr.tenant_id=m.tenant_id AND mr.membership_id=m.id
            AND rp.permission_code IN ('academic.exam.manage','academic.teacher.work')
      );
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Exam permission required' USING ERRCODE='42501';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM iam.branch_grant b
        WHERE b.tenant_id=tenant AND b.membership_id=reviewer AND b.branch_id=target_branch
    ) THEN
        RAISE EXCEPTION 'Branch unavailable' USING ERRCODE='23503';
    END IF;

    manager := academic.teaching_permission(reviewer,'academic.exam.manage');
    RETURN jsonb_build_object(
        'subjects',coalesce((SELECT jsonb_agg(to_jsonb(subjects) ORDER BY subjects.class,subjects.subject)
            FROM (SELECT DISTINCT g.id AS "groupId",g.code AS class,y.code AS year,a.subject_name AS subject
                  FROM academic.teaching_assignment a
                  JOIN academic.learning_group g ON g.tenant_id=a.tenant_id AND g.id=a.group_id
                  JOIN academic.academic_year y ON y.tenant_id=g.tenant_id AND y.id=g.year_id
                  WHERE a.tenant_id=tenant AND a.branch_id=target_branch AND manager) subjects),'[]'::jsonb),
        'exams',coalesce((SELECT jsonb_agg(jsonb_build_object('id',x.id,'title',x.title,'class',g.code,
            'year',y.code,'subject',x.subject,'date',x.exam_day,'start',to_char(x.starts_at,'HH24:MI'),
            'end',to_char(x.ends_at,'HH24:MI'),'room',x.room,'max',x.maximum::text,'pass',x.pass_mark::text,
            'published',x.published_at IS NOT NULL,'revision',x.revision,
            'results',coalesce((SELECT jsonb_agg(jsonb_build_object('id',r.enrollment_id,'studentId',p.id,
                'name',p.legal_name,'number',p.student_no,'score',r.score::text,'absent',r.absent,
                'grade',CASE WHEN r.absent THEN 'Absent' WHEN r.score IS NULL THEN NULL
                    WHEN r.score<x.pass_mark THEN 'Fail' WHEN r.score*100>=x.maximum*90 THEN 'A'
                    WHEN r.score*100>=x.maximum*75 THEN 'B' WHEN r.score*100>=x.maximum*60 THEN 'C' ELSE 'D' END)
                ORDER BY p.legal_name,p.student_no)
                FROM academic.exam_result r JOIN student.enrollment e ON e.tenant_id=r.tenant_id AND e.id=r.enrollment_id
                JOIN student.person p ON p.tenant_id=e.tenant_id AND p.id=e.student_id
                WHERE r.tenant_id=x.tenant_id AND r.branch_id=x.branch_id AND r.exam_id=x.id),'[]'::jsonb))
            ORDER BY x.exam_day DESC,x.starts_at,x.id)
            FROM academic.exam x JOIN academic.learning_group g ON g.tenant_id=x.tenant_id AND g.id=x.group_id
            JOIN academic.academic_year y ON y.tenant_id=g.tenant_id AND y.id=g.year_id
            WHERE x.tenant_id=tenant AND x.branch_id=target_branch AND (manager OR academic.teacher_scope(reviewer,target_branch,x.group_id,x.subject))),'[]'::jsonb));
END;
$$;

CREATE OR REPLACE FUNCTION academic.homework_board(actor_issuer text,actor_subject text,target_branch uuid,month_start date,selected uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    tenant uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    reviewer uuid;
    manager boolean;
BEGIN
    SELECT m.id INTO reviewer FROM iam.membership m
    WHERE m.tenant_id=tenant AND m.issuer=actor_issuer AND m.subject=actor_subject AND m.status='ACTIVE'
      AND platform.active_runtime_tenant()
      AND EXISTS (
          SELECT 1 FROM iam.membership_role mr JOIN iam.role_permission rp
            ON rp.tenant_id=mr.tenant_id AND rp.role_id=mr.role_id
          WHERE mr.tenant_id=m.tenant_id AND mr.membership_id=m.id
            AND rp.permission_code IN ('academic.homework.manage','academic.teacher.work')
      );
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Homework permission required' USING ERRCODE='42501';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM iam.branch_grant b
        WHERE b.tenant_id=tenant AND b.membership_id=reviewer AND b.branch_id=target_branch
    ) THEN
        RAISE EXCEPTION 'Branch unavailable' USING ERRCODE='23503';
    END IF;

    manager := academic.teaching_permission(reviewer,'academic.homework.manage');
    IF selected IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM academic.homework h
        WHERE h.tenant_id=tenant AND h.branch_id=target_branch AND h.id=selected
          AND (manager OR academic.teacher_scope(reviewer,target_branch,h.group_id,h.subject))
    ) THEN RAISE EXCEPTION 'Assignment unavailable' USING ERRCODE='23503'; END IF;
    RETURN jsonb_build_object(
        'subjects',coalesce((SELECT jsonb_agg(to_jsonb(subjects) ORDER BY subjects.class,subjects.subject)
            FROM (SELECT DISTINCT g.id AS "groupId",g.code AS class,y.code AS year,a.subject_name AS subject
                FROM academic.teaching_assignment a
                JOIN academic.learning_group g ON g.tenant_id=a.tenant_id AND g.id=a.group_id
                JOIN academic.academic_year y ON y.tenant_id=g.tenant_id AND y.id=g.year_id
                WHERE a.tenant_id=tenant AND a.branch_id=target_branch
                  AND (manager OR academic.teacher_scope(reviewer,target_branch,g.id,a.subject_name))
                  AND y.starts_on<month_start+interval '1 month' AND y.ends_on>=month_start) subjects),'[]'::jsonb),
        'items',coalesce((SELECT jsonb_agg(jsonb_build_object(
            'id',h.id,'groupId',h.group_id,'class',g.code,'subject',h.subject,'title',h.title,
            'instructions',CASE WHEN h.id=selected THEN h.instructions END,
            'due',h.due_on,'revision',h.revision,'published',h.published_at IS NOT NULL,
            'overdue',h.published_at IS NOT NULL AND h.due_on<(statement_timestamp() AT TIME ZONE 'Asia/Kolkata')::date,
            'completed',(SELECT count(*) FROM academic.homework_completion c WHERE c.tenant_id=h.tenant_id
                AND c.branch_id=h.branch_id AND c.homework_id=h.id AND c.completed_at IS NOT NULL),
            'total',(SELECT count(*) FROM academic.homework_completion c WHERE c.tenant_id=h.tenant_id
                AND c.branch_id=h.branch_id AND c.homework_id=h.id))
            ORDER BY h.due_on,h.title,h.id)
            FROM academic.homework h JOIN academic.learning_group g ON g.tenant_id=h.tenant_id AND g.id=h.group_id
            WHERE h.tenant_id=tenant AND h.branch_id=target_branch
              AND (manager OR academic.teacher_scope(reviewer,target_branch,h.group_id,h.subject))
              AND (h.id=selected OR (h.due_on>=month_start AND h.due_on<month_start+interval '1 month'))),'[]'::jsonb),
        'students',coalesce((SELECT jsonb_agg(jsonb_build_object('id',e.id,'number',p.student_no,
            'name',p.legal_name,'completed',c.completed_at IS NOT NULL) ORDER BY p.legal_name,p.student_no,e.id)
            FROM academic.homework_completion c
            JOIN student.enrollment e ON e.tenant_id=c.tenant_id AND e.id=c.enrollment_id
            JOIN student.person p ON p.tenant_id=e.tenant_id AND p.id=e.student_id
            WHERE c.tenant_id=tenant AND c.branch_id=target_branch AND c.homework_id=selected),'[]'::jsonb));
END;
$$;

CREATE OR REPLACE FUNCTION academic.change_exam(actor uuid,site uuid,data jsonb) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    school uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    op text := data->>'action';
    target uuid := (data->>'id')::uuid;
    classroom uuid := (data->>'groupId')::uuid;
    day_on date := (data->>'date')::date;
    begin_at time := (data->>'start')::time;
    finish_at time := (data->>'end')::time;
    location text := regexp_replace(data->>'room','[[:space:]]+',' ','g');
    exam_row record;
    mark record;
BEGIN
    IF NOT academic.teaching_command(actor,site,'exam',op,target,data)
    THEN RAISE EXCEPTION 'Assignment or access unavailable' USING ERRCODE='23503'; END IF;
    INSERT INTO academic.plan_revision AS v(tenant_id,branch_id) VALUES(school,site)
        ON CONFLICT(tenant_id,branch_id) DO UPDATE SET revision=v.revision+1;
    IF op='SCHEDULE' THEN
        IF NOT EXISTS (
            SELECT 1 FROM academic.teaching_assignment a
            JOIN academic.learning_group g ON g.tenant_id=a.tenant_id AND g.id=a.group_id
            JOIN academic.academic_year y ON y.tenant_id=g.tenant_id AND y.id=g.year_id
            WHERE a.tenant_id=school AND a.branch_id=site AND a.group_id=classroom
                AND a.subject_name=data->>'subject' AND day_on BETWEEN y.starts_on AND y.ends_on
        ) THEN RAISE EXCEPTION 'Class, subject or exam date unavailable' USING ERRCODE='23503'; END IF;
        IF EXISTS(SELECT 1 FROM academic.exam x WHERE x.tenant_id=school AND x.branch_id=site
            AND x.exam_day=day_on AND x.starts_at<finish_at AND x.ends_at>begin_at
            AND (x.group_id=classroom OR lower(x.room)=lower(location)))
        THEN RAISE EXCEPTION 'Exam overlaps' USING ERRCODE='23505'; END IF;
        INSERT INTO academic.exam(tenant_id,branch_id,group_id,subject,title,exam_day,starts_at,ends_at,room,maximum,pass_mark)
        VALUES(school,site,classroom,data->>'subject',data->>'title',day_on,begin_at,finish_at,location,
            (data->>'max')::numeric,(data->>'pass')::numeric) RETURNING id INTO target;
        RETURN target;
    END IF;
    SELECT * INTO exam_row FROM academic.exam x
    WHERE x.tenant_id=school AND x.branch_id=site AND x.id=target;
    IF NOT FOUND THEN RAISE EXCEPTION 'Exam unavailable' USING ERRCODE='23503'; END IF;
    IF exam_row.published_at IS NOT NULL OR exam_row.revision<>(data->>'revision')::bigint THEN
        RAISE EXCEPTION 'Exam changed or published' USING ERRCODE='23505';
    END IF;
    IF op='ROSTER' THEN
        INSERT INTO academic.exam_result(tenant_id,branch_id,exam_id,enrollment_id)
        SELECT school,site,target,e.id FROM student.enrollment e
        WHERE e.tenant_id=school AND e.group_id=exam_row.group_id AND e.status='ACTIVE' AND e.starts_on<=exam_row.exam_day
        ON CONFLICT DO NOTHING;
    ELSIF op='MARK' THEN
        FOR mark IN SELECT * FROM jsonb_to_recordset(data->'marks') AS x(id uuid,score numeric,absent boolean)
        LOOP
            IF mark.score>exam_row.maximum THEN RAISE EXCEPTION 'Score exceeds maximum' USING ERRCODE='23505'; END IF;
            UPDATE academic.exam_result r SET score=mark.score,absent=mark.absent,recorded_at=clock_timestamp(),recorded_by=actor
            WHERE r.tenant_id=school AND r.branch_id=site AND r.exam_id=target AND r.enrollment_id=mark.id;
            IF NOT FOUND THEN RAISE EXCEPTION 'Student unavailable' USING ERRCODE='23503'; END IF;
        END LOOP;
    ELSIF op='PUBLISH' THEN
        IF NOT EXISTS (SELECT 1 FROM academic.exam_result r WHERE r.tenant_id=school AND r.branch_id=site AND r.exam_id=target)
            OR EXISTS (SELECT 1 FROM academic.exam_result r WHERE r.tenant_id=school AND r.branch_id=site AND r.exam_id=target
                AND r.score IS NULL AND NOT r.absent)
            OR EXISTS (SELECT 1 FROM student.enrollment e
                WHERE e.tenant_id=school AND e.group_id=exam_row.group_id AND e.status='ACTIVE' AND e.starts_on<=exam_row.exam_day
                  AND NOT EXISTS (SELECT 1 FROM academic.exam_result r WHERE r.tenant_id=school
                    AND r.branch_id=site AND r.exam_id=target AND r.enrollment_id=e.id))
        THEN RAISE EXCEPTION 'Complete the roster and marks first' USING ERRCODE='23505'; END IF;
        UPDATE academic.exam SET published_at=clock_timestamp() WHERE tenant_id=school AND branch_id=site AND id=target;
    END IF;
    UPDATE academic.exam SET revision=revision+1 WHERE tenant_id=school AND branch_id=site AND id=target;
    RETURN target;
END;
$$;

CREATE OR REPLACE FUNCTION academic.change_homework(actor uuid,site uuid,data jsonb) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    school uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    op text := data->>'action';
    target uuid := (data->>'id')::uuid;
    classroom uuid := (data->>'groupId')::uuid;
    deadline date := (data->>'due')::date;
    assignment record;
    mark record;
BEGIN
    IF NOT academic.teaching_command(actor,site,'homework',op,target,data)
    THEN RAISE EXCEPTION 'Assignment or access unavailable' USING ERRCODE='23503'; END IF;
    IF op IN ('CREATE','EDIT') AND NOT EXISTS (
        SELECT 1 FROM academic.teaching_assignment a
        JOIN academic.learning_group g ON g.tenant_id=a.tenant_id AND g.id=a.group_id
        JOIN academic.academic_year y ON y.tenant_id=g.tenant_id AND y.id=g.year_id
        WHERE a.tenant_id=school AND a.branch_id=site AND a.group_id=classroom
          AND a.subject_name=data->>'subject' AND deadline BETWEEN y.starts_on AND y.ends_on
    ) THEN RAISE EXCEPTION 'Class, subject or due date unavailable' USING ERRCODE='23503'; END IF;

    IF op='CREATE' THEN
        INSERT INTO academic.homework(tenant_id,branch_id,group_id,subject,title,instructions,due_on,changed_by)
        VALUES(school,site,classroom,data->>'subject',data->>'title',data->>'instructions',deadline,actor)
        RETURNING id INTO target;
        RETURN target;
    END IF;
    SELECT * INTO assignment FROM academic.homework h
    WHERE h.tenant_id=school AND h.branch_id=site AND h.id=target FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Assignment unavailable' USING ERRCODE='23503'; END IF;
    IF assignment.revision<>(data->>'revision')::bigint OR
        ((op='COMPLETE')<>(assignment.published_at IS NOT NULL))
    THEN RAISE EXCEPTION 'Assignment changed' USING ERRCODE='23505'; END IF;

    IF op='EDIT' THEN
        UPDATE academic.homework SET group_id=classroom,subject=data->>'subject',
            title=data->>'title',instructions=data->>'instructions',due_on=deadline
        WHERE tenant_id=school AND branch_id=site AND id=target;
    ELSIF op='PUBLISH' THEN
        INSERT INTO academic.homework_completion(tenant_id,branch_id,homework_id,enrollment_id)
        SELECT school,site,target,e.id FROM student.enrollment e WHERE e.tenant_id=school
            AND e.group_id=assignment.group_id AND e.starts_on<=assignment.due_on AND e.status='ACTIVE';
        IF NOT FOUND THEN RAISE EXCEPTION 'No eligible students' USING ERRCODE='23505'; END IF;
        UPDATE academic.homework SET published_at=clock_timestamp()
        WHERE tenant_id=school AND branch_id=site AND id=target;
    ELSIF op='COMPLETE' THEN
        FOR mark IN SELECT * FROM jsonb_to_recordset(data->'marks') AS x(id uuid,completed boolean)
        LOOP
            UPDATE academic.homework_completion c
            SET completed_at=CASE WHEN mark.completed THEN coalesce(c.completed_at,clock_timestamp()) END,
                completed_by=CASE WHEN mark.completed THEN coalesce(c.completed_by,actor) END
            WHERE c.tenant_id=school AND c.branch_id=site AND c.homework_id=target AND c.enrollment_id=mark.id;
            IF NOT FOUND THEN RAISE EXCEPTION 'Student unavailable' USING ERRCODE='23503'; END IF;
        END LOOP;
    END IF;
    UPDATE academic.homework SET revision=revision+1,changed_by=actor,changed_at=clock_timestamp()
    WHERE tenant_id=school AND branch_id=site AND id=target;
    RETURN target;
END;
$$;
