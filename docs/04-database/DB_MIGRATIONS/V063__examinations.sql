CREATE TABLE academic.exam (
    tenant_id uuid NOT NULL, branch_id uuid NOT NULL, id uuid NOT NULL DEFAULT gen_random_uuid(),
    group_id uuid NOT NULL, subject text NOT NULL, title text NOT NULL,
    exam_day date NOT NULL, starts_at time NOT NULL, ends_at time NOT NULL CHECK(ends_at>starts_at),
    room text NOT NULL, maximum numeric(8,2) NOT NULL CHECK(maximum>0),
    pass_mark numeric(8,2) NOT NULL CHECK(pass_mark>=0 AND pass_mark<=maximum),
    published_at timestamptz, revision bigint NOT NULL DEFAULT 1,
    PRIMARY KEY(tenant_id,branch_id,id),
    FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id),
    FOREIGN KEY(tenant_id,group_id) REFERENCES academic.learning_group(tenant_id,id)
);
CREATE TABLE academic.exam_result (
    tenant_id uuid NOT NULL, branch_id uuid NOT NULL, exam_id uuid NOT NULL, enrollment_id uuid NOT NULL,
    score numeric(8,2) CHECK(score>=0), absent boolean NOT NULL DEFAULT false,
    recorded_by uuid, recorded_at timestamptz, CHECK(NOT absent OR score IS NULL),
    PRIMARY KEY(tenant_id,branch_id,exam_id,enrollment_id),
    FOREIGN KEY(tenant_id,branch_id,exam_id) REFERENCES academic.exam(tenant_id,branch_id,id),
    FOREIGN KEY(tenant_id,enrollment_id) REFERENCES student.enrollment(tenant_id,id),
    FOREIGN KEY(tenant_id,recorded_by) REFERENCES iam.membership(tenant_id,id)
);
ALTER TABLE academic.exam ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.exam FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON academic.exam
    USING (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid)
    WITH CHECK (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid);
ALTER TABLE academic.exam_result ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.exam_result FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON academic.exam_result
    USING (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid)
    WITH CHECK (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid);
CREATE ROLE etutor_exam_manager NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA academic TO etutor_exam_manager;
GRANT USAGE ON SCHEMA iam, platform TO etutor_exam_manager;
GRANT EXECUTE ON FUNCTION platform.active_runtime_tenant() TO etutor_exam_manager;
GRANT SELECT (tenant_id,id,issuer,subject,status) ON iam.membership TO etutor_exam_manager;
GRANT SELECT (tenant_id,role_id,membership_id) ON iam.membership_role TO etutor_exam_manager;
GRANT SELECT (tenant_id,role_id,permission_code) ON iam.role_permission TO etutor_exam_manager;
GRANT SELECT (tenant_id,branch_id,membership_id) ON iam.branch_grant TO etutor_exam_manager;
GRANT SELECT (tenant_id,id,branch_id,year_id,code) ON academic.learning_group TO etutor_exam_manager;
GRANT SELECT (tenant_id,id,code,starts_on,ends_on) ON academic.academic_year TO etutor_exam_manager;
GRANT SELECT (tenant_id,branch_id,id,group_id,subject_name) ON academic.teaching_assignment TO etutor_exam_manager;
GRANT USAGE ON SCHEMA student TO etutor_exam_manager;
GRANT SELECT (tenant_id,id,group_id,student_id,starts_on,status) ON student.enrollment TO etutor_exam_manager;
GRANT SELECT (tenant_id,id,legal_name,student_no) ON student.person TO etutor_exam_manager;
GRANT SELECT,INSERT,UPDATE ON academic.exam,academic.exam_result,academic.plan_revision TO etutor_exam_manager;

CREATE FUNCTION academic.exam_register(actor_issuer text,actor_subject text,target_branch uuid) RETURNS jsonb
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
            AND rp.permission_code='academic.exam.manage'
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

    RETURN jsonb_build_object(
        'subjects',coalesce((SELECT jsonb_agg(to_jsonb(subjects) ORDER BY subjects.class,subjects.subject)
            FROM (SELECT DISTINCT g.id AS "groupId",g.code AS class,y.code AS year,a.subject_name AS subject
                  FROM academic.teaching_assignment a
                  JOIN academic.learning_group g ON g.tenant_id=a.tenant_id AND g.id=a.group_id
                  JOIN academic.academic_year y ON y.tenant_id=g.tenant_id AND y.id=g.year_id
                  WHERE a.tenant_id=tenant AND a.branch_id=target_branch) subjects),'[]'::jsonb),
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
            WHERE x.tenant_id=tenant AND x.branch_id=target_branch),'[]'::jsonb));
END;
$$;

CREATE FUNCTION academic.change_exam(actor uuid,site uuid,data jsonb) RETURNS uuid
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
    IF NOT EXISTS (SELECT 1 FROM iam.membership m
        JOIN iam.membership_role mr ON mr.tenant_id=m.tenant_id AND mr.membership_id=m.id
        JOIN iam.role_permission rp ON rp.tenant_id=mr.tenant_id AND rp.role_id=mr.role_id
        JOIN iam.branch_grant b ON b.tenant_id=m.tenant_id AND b.membership_id=m.id
        WHERE m.tenant_id=school AND m.id=actor AND m.status='ACTIVE' AND platform.active_runtime_tenant()
          AND rp.permission_code='academic.exam.manage' AND b.branch_id=site)
    THEN RAISE EXCEPTION 'Permission denied' USING ERRCODE='42501'; END IF;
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
ALTER FUNCTION academic.exam_register(text,text,uuid) OWNER TO etutor_exam_manager;
ALTER FUNCTION academic.change_exam(uuid,uuid,jsonb) OWNER TO etutor_exam_manager;
REVOKE CREATE ON SCHEMA academic FROM etutor_exam_manager;
REVOKE ALL ON FUNCTION academic.exam_register(text,text,uuid),academic.change_exam(uuid,uuid,jsonb) FROM PUBLIC;
