CREATE TABLE student.daily_mark (
    tenant_id uuid NOT NULL,
    enrollment_id uuid NOT NULL,
    day_on date NOT NULL,
    mark text NOT NULL CHECK (mark IN ('PRESENT','LATE','ABSENT','EXCUSED')),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision>0),
    marked_by uuid NOT NULL,
    marked_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY(tenant_id,enrollment_id,day_on),
    FOREIGN KEY(tenant_id,enrollment_id) REFERENCES student.enrollment(tenant_id,id),
    FOREIGN KEY(tenant_id,marked_by) REFERENCES iam.membership(tenant_id,id)
);
ALTER TABLE student.daily_mark ENABLE ROW LEVEL SECURITY;
ALTER TABLE student.daily_mark FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON student.daily_mark
    USING (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid)
    WITH CHECK (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid);

CREATE ROLE etutor_attendance_manager NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA student TO etutor_attendance_manager;
GRANT USAGE ON SCHEMA iam, platform TO etutor_attendance_manager;
GRANT EXECUTE ON FUNCTION platform.active_runtime_tenant() TO etutor_attendance_manager;
GRANT SELECT (tenant_id,id,issuer,subject,status) ON iam.membership TO etutor_attendance_manager;
GRANT SELECT (tenant_id,role_id,membership_id) ON iam.membership_role TO etutor_attendance_manager;
GRANT SELECT (tenant_id,role_id,permission_code) ON iam.role_permission TO etutor_attendance_manager;
GRANT SELECT (tenant_id,branch_id,membership_id) ON iam.branch_grant TO etutor_attendance_manager;
GRANT USAGE ON SCHEMA student, academic TO etutor_attendance_manager;
GRANT SELECT (tenant_id,id,legal_name,student_no) ON student.person TO etutor_attendance_manager;
GRANT SELECT (tenant_id,id,student_id,group_id,starts_on,status) ON student.enrollment TO etutor_attendance_manager;
GRANT SELECT (tenant_id,id,branch_id) ON academic.learning_group TO etutor_attendance_manager;
GRANT SELECT, INSERT, UPDATE ON student.daily_mark TO etutor_attendance_manager;

CREATE FUNCTION student.attendance_register(actor_issuer text,actor_subject text,target_branch uuid,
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
            AND rp.permission_code='admission.application.enroll'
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

CREATE FUNCTION student.mark_attendance(member_id uuid,target_branch uuid,target_group uuid,
    target_day date,marks jsonb) RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    tenant uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    item record;
    saved integer := 0;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM iam.membership m
        JOIN iam.membership_role mr ON mr.tenant_id=m.tenant_id AND mr.membership_id=m.id
        JOIN iam.role_permission rp ON rp.tenant_id=mr.tenant_id AND rp.role_id=mr.role_id
        JOIN iam.branch_grant bg ON bg.tenant_id=m.tenant_id AND bg.membership_id=m.id
        WHERE m.tenant_id=tenant AND m.id=member_id AND m.status='ACTIVE' AND platform.active_runtime_tenant()
          AND rp.permission_code='admission.application.enroll' AND bg.branch_id=target_branch
    ) THEN RAISE EXCEPTION 'Permission denied' USING ERRCODE='42501'; END IF;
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
ALTER FUNCTION student.attendance_register(text,text,uuid,uuid,date) OWNER TO etutor_attendance_manager;
ALTER FUNCTION student.mark_attendance(uuid,uuid,uuid,date,jsonb) OWNER TO etutor_attendance_manager;
REVOKE CREATE ON SCHEMA student FROM etutor_attendance_manager;
REVOKE ALL ON FUNCTION student.attendance_register(text,text,uuid,uuid,date),
    student.mark_attendance(uuid,uuid,uuid,date,jsonb) FROM PUBLIC;
