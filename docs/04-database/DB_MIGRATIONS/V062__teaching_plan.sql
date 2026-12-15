CREATE TABLE academic.teacher_profile (
    tenant_id uuid NOT NULL, branch_id uuid NOT NULL, id uuid NOT NULL DEFAULT gen_random_uuid(),
    staff_code text NOT NULL CHECK(length(staff_code) BETWEEN 1 AND 32),
    display_name text NOT NULL CHECK(length(display_name) BETWEEN 1 AND 120),
    email text NOT NULL CHECK(length(email)<=254),
    active boolean NOT NULL DEFAULT true, revision bigint NOT NULL DEFAULT 1,
    PRIMARY KEY(tenant_id,branch_id,id), UNIQUE(tenant_id,branch_id,staff_code),
    FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id)
);
CREATE TABLE academic.teaching_assignment (
    tenant_id uuid NOT NULL, branch_id uuid NOT NULL, id uuid NOT NULL DEFAULT gen_random_uuid(),
    teacher_id uuid NOT NULL, group_id uuid NOT NULL, subject_name text NOT NULL CHECK(length(subject_name) BETWEEN 1 AND 100),
    PRIMARY KEY(tenant_id,branch_id,id),
    FOREIGN KEY(tenant_id,branch_id,teacher_id) REFERENCES academic.teacher_profile(tenant_id,branch_id,id),
    FOREIGN KEY(tenant_id,group_id) REFERENCES academic.learning_group(tenant_id,id)
);
CREATE UNIQUE INDEX teaching_subject_once ON academic.teaching_assignment
    (tenant_id,branch_id,teacher_id,group_id,lower(subject_name));
CREATE TABLE academic.weekly_period (
    tenant_id uuid NOT NULL, branch_id uuid NOT NULL, id uuid NOT NULL DEFAULT gen_random_uuid(),
    assignment_id uuid NOT NULL, weekday integer NOT NULL CHECK(weekday BETWEEN 1 AND 7),
    starts_at time NOT NULL, ends_at time NOT NULL, room text NOT NULL CHECK(length(room) BETWEEN 1 AND 64),
    revision bigint NOT NULL DEFAULT 1, CHECK(starts_at<ends_at),
    PRIMARY KEY(tenant_id,branch_id,id),
    FOREIGN KEY(tenant_id,branch_id,assignment_id) REFERENCES academic.teaching_assignment(tenant_id,branch_id,id)
);
-- Serialize edits to one branch before checking overlapping periods or removing assignments.
CREATE TABLE academic.plan_revision (
    tenant_id uuid NOT NULL, branch_id uuid NOT NULL, revision bigint NOT NULL DEFAULT 1,
    PRIMARY KEY(tenant_id,branch_id),
    FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id)
);
ALTER TABLE academic.teacher_profile ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.teacher_profile FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON academic.teacher_profile
    USING (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid)
    WITH CHECK (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid);
ALTER TABLE academic.teaching_assignment ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.teaching_assignment FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON academic.teaching_assignment
    USING (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid)
    WITH CHECK (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid);
ALTER TABLE academic.weekly_period ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.weekly_period FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON academic.weekly_period
    USING (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid)
    WITH CHECK (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid);
ALTER TABLE academic.plan_revision ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.plan_revision FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON academic.plan_revision
    USING (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid)
    WITH CHECK (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid);
CREATE ROLE etutor_scheduler NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA academic TO etutor_scheduler;
GRANT USAGE ON SCHEMA iam, platform TO etutor_scheduler;
GRANT EXECUTE ON FUNCTION platform.active_runtime_tenant() TO etutor_scheduler;
GRANT SELECT (tenant_id,id,issuer,subject,status) ON iam.membership TO etutor_scheduler;
GRANT SELECT (tenant_id,role_id,membership_id) ON iam.membership_role TO etutor_scheduler;
GRANT SELECT (tenant_id,role_id,permission_code) ON iam.role_permission TO etutor_scheduler;
GRANT SELECT (tenant_id,branch_id,membership_id) ON iam.branch_grant TO etutor_scheduler;
GRANT SELECT (tenant_id,id,branch_id,year_id,code) ON academic.learning_group TO etutor_scheduler;
GRANT SELECT (tenant_id,id,code,starts_on,ends_on) ON academic.academic_year TO etutor_scheduler;
GRANT SELECT,INSERT,UPDATE ON academic.teacher_profile,academic.plan_revision TO etutor_scheduler;
GRANT SELECT,INSERT,DELETE ON academic.teaching_assignment TO etutor_scheduler;
GRANT SELECT,INSERT,UPDATE,DELETE ON academic.weekly_period TO etutor_scheduler;

CREATE FUNCTION academic.teaching_plan(actor_issuer text,actor_subject text,target_branch uuid) RETURNS jsonb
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
            AND rp.permission_code='academic.timetable.manage'
      );
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Timetable permission required' USING ERRCODE='42501';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM iam.branch_grant b
        WHERE b.tenant_id=tenant AND b.membership_id=reviewer AND b.branch_id=target_branch
    ) THEN
        RAISE EXCEPTION 'Branch unavailable' USING ERRCODE='23503';
    END IF;

    RETURN jsonb_build_object(
        'teachers',coalesce((SELECT jsonb_agg(jsonb_build_object('id',t.id,'code',t.staff_code,
            'name',t.display_name,'email',t.email,'active',t.active,'revision',t.revision) ORDER BY t.display_name,t.id)
            FROM academic.teacher_profile t WHERE t.tenant_id=tenant AND t.branch_id=target_branch),'[]'::jsonb),
        'groups',coalesce((SELECT jsonb_agg(jsonb_build_object('id',g.id,'code',g.code,'year',y.code,
            'start',y.starts_on,'end',y.ends_on) ORDER BY y.starts_on DESC,g.code)
            FROM academic.learning_group g JOIN academic.academic_year y ON y.tenant_id=g.tenant_id AND y.id=g.year_id
            WHERE g.tenant_id=tenant AND g.branch_id=target_branch),'[]'::jsonb),
        'assignments',coalesce((SELECT jsonb_agg(jsonb_build_object('id',a.id,'teacherId',a.teacher_id,
            'groupId',a.group_id,'subject',a.subject_name) ORDER BY a.subject_name,a.id)
            FROM academic.teaching_assignment a WHERE a.tenant_id=tenant AND a.branch_id=target_branch),'[]'::jsonb),
        'periods',coalesce((SELECT jsonb_agg(jsonb_build_object('id',p.id,'assignmentId',p.assignment_id,
            'day',p.weekday,'start',to_char(p.starts_at,'HH24:MI'),'end',to_char(p.ends_at,'HH24:MI'),
            'room',p.room,'revision',p.revision) ORDER BY p.weekday,p.starts_at,p.room)
            FROM academic.weekly_period p WHERE p.tenant_id=tenant AND p.branch_id=target_branch),'[]'::jsonb));
END;
$$;

CREATE FUNCTION academic.change_teaching_plan(actor uuid,site uuid,data jsonb) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    school uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    op text := data->>'action';
    target uuid := (data->>'id')::uuid;
    expected bigint := (data->>'revision')::bigint;
    result_id uuid;
    lesson record;
    day_num integer;
    begin_time time;
    finish_time time;
    location_name text;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM iam.membership m
        JOIN iam.membership_role mr ON mr.tenant_id=m.tenant_id AND mr.membership_id=m.id
        JOIN iam.role_permission rp ON rp.tenant_id=mr.tenant_id AND rp.role_id=mr.role_id
        JOIN iam.branch_grant b ON b.tenant_id=m.tenant_id AND b.membership_id=m.id
        WHERE m.tenant_id=school AND m.id=actor AND m.status='ACTIVE' AND platform.active_runtime_tenant()
          AND rp.permission_code='academic.timetable.manage' AND b.branch_id=site)
    THEN RAISE EXCEPTION 'Permission denied' USING ERRCODE='42501'; END IF;
    INSERT INTO academic.plan_revision AS v(tenant_id,branch_id) VALUES(school,site)
        ON CONFLICT(tenant_id,branch_id) DO UPDATE SET revision=v.revision+1;
    IF op='CREATE_TEACHER' THEN
        INSERT INTO academic.teacher_profile(tenant_id,branch_id,staff_code,display_name,email)
        VALUES(school,site,upper(data->>'code'),data->>'name',data->>'email') RETURNING id INTO result_id;
    ELSIF op='EDIT_TEACHER' THEN
        IF NOT (data->>'active')::boolean AND EXISTS (
            SELECT 1 FROM academic.teaching_assignment a JOIN academic.weekly_period p
              ON p.tenant_id=a.tenant_id AND p.branch_id=a.branch_id AND p.assignment_id=a.id
            WHERE a.tenant_id=school AND a.branch_id=site AND a.teacher_id=target)
        THEN RAISE EXCEPTION 'Remove periods first' USING ERRCODE='23505'; END IF;
        UPDATE academic.teacher_profile SET display_name=data->>'name',email=data->>'email',
            active=(data->>'active')::boolean,revision=revision+1
        WHERE tenant_id=school AND branch_id=site AND id=target AND revision=expected RETURNING id INTO result_id;
    ELSIF op='ASSIGN' THEN
        INSERT INTO academic.teaching_assignment(tenant_id,branch_id,teacher_id,group_id,subject_name)
        SELECT school,site,t.id,g.id,data->>'subject' FROM academic.teacher_profile t
        JOIN academic.learning_group g ON g.tenant_id=t.tenant_id AND g.branch_id=t.branch_id
        WHERE t.tenant_id=school AND t.branch_id=site AND t.active AND t.id=(data->>'teacherId')::uuid
          AND g.id=(data->>'groupId')::uuid RETURNING id INTO result_id;
        IF NOT FOUND THEN RAISE EXCEPTION 'Teacher or group unavailable' USING ERRCODE='23503'; END IF;
    ELSIF op='UNASSIGN' THEN
        IF EXISTS (SELECT 1 FROM academic.weekly_period WHERE tenant_id=school AND branch_id=site AND assignment_id=target)
        THEN RAISE EXCEPTION 'Remove periods first' USING ERRCODE='23505'; END IF;
        DELETE FROM academic.teaching_assignment WHERE tenant_id=school AND branch_id=site AND id=target RETURNING id INTO result_id;
    ELSIF op='REMOVE_PERIOD' THEN
        DELETE FROM academic.weekly_period WHERE tenant_id=school AND branch_id=site AND id=target
            AND revision=expected RETURNING id INTO result_id;
    ELSIF op IN ('SCHEDULE','RESCHEDULE') THEN
        SELECT a.id,a.teacher_id,a.group_id,y.starts_on,y.ends_on INTO lesson
        FROM academic.teaching_assignment a JOIN academic.teacher_profile t
          ON t.tenant_id=a.tenant_id AND t.branch_id=a.branch_id AND t.id=a.teacher_id
        JOIN academic.learning_group g ON g.tenant_id=a.tenant_id AND g.branch_id=a.branch_id AND g.id=a.group_id
        JOIN academic.academic_year y ON y.tenant_id=g.tenant_id AND y.id=g.year_id
        WHERE a.tenant_id=school AND a.branch_id=site AND a.id=(data->>'assignmentId')::uuid AND t.active;
        IF NOT FOUND THEN RAISE EXCEPTION 'Assignment unavailable' USING ERRCODE='23503'; END IF;
        day_num := (data->>'day')::integer;
        begin_time := (data->>'start')::time;
        finish_time := (data->>'end')::time;
        location_name := regexp_replace(btrim(data->>'room'),'[[:space:]]+',' ','g');
        IF EXISTS (
            SELECT 1 FROM academic.weekly_period p JOIN academic.teaching_assignment a
              ON a.tenant_id=p.tenant_id AND a.branch_id=p.branch_id AND a.id=p.assignment_id
            JOIN academic.learning_group g ON g.tenant_id=a.tenant_id AND g.id=a.group_id
            JOIN academic.academic_year y ON y.tenant_id=g.tenant_id AND y.id=g.year_id
            WHERE p.tenant_id=school AND p.branch_id=site AND p.weekday=day_num
              AND (op='SCHEDULE' OR p.id<>target) AND p.starts_at<finish_time AND p.ends_at>begin_time
              AND y.starts_on<=lesson.ends_on AND lesson.starts_on<=y.ends_on
              AND (a.teacher_id=lesson.teacher_id OR a.group_id=lesson.group_id OR lower(p.room)=lower(location_name))
        ) THEN RAISE EXCEPTION 'Timetable conflict' USING ERRCODE='23505'; END IF;
        IF op='SCHEDULE' THEN
            INSERT INTO academic.weekly_period(tenant_id,branch_id,assignment_id,weekday,starts_at,ends_at,room)
            VALUES(school,site,lesson.id,day_num,begin_time,finish_time,location_name) RETURNING id INTO result_id;
        ELSE
            UPDATE academic.weekly_period SET assignment_id=lesson.id,weekday=day_num,starts_at=begin_time,
                ends_at=finish_time,room=location_name,revision=revision+1
            WHERE tenant_id=school AND branch_id=site AND id=target AND revision=expected RETURNING id INTO result_id;
        END IF;
    END IF;
    IF result_id IS NULL THEN RAISE EXCEPTION 'Stale entry' USING ERRCODE='23505'; END IF;
    RETURN result_id;
END;
$$;
ALTER FUNCTION academic.teaching_plan(text,text,uuid) OWNER TO etutor_scheduler;
ALTER FUNCTION academic.change_teaching_plan(uuid,uuid,jsonb) OWNER TO etutor_scheduler;
REVOKE CREATE ON SCHEMA academic FROM etutor_scheduler;
REVOKE ALL ON FUNCTION academic.teaching_plan(text,text,uuid),academic.change_teaching_plan(uuid,uuid,jsonb) FROM PUBLIC;
