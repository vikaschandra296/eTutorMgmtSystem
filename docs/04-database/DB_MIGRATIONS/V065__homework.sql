CREATE TABLE academic.homework (
    tenant_id uuid NOT NULL,
    branch_id uuid NOT NULL,
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    group_id uuid NOT NULL,
    subject text NOT NULL CHECK(length(subject) BETWEEN 1 AND 100),
    title text NOT NULL CHECK(length(title) BETWEEN 1 AND 120),
    instructions text NOT NULL CHECK(length(instructions) BETWEEN 1 AND 2000),
    due_on date NOT NULL,
    published_at timestamptz,
    revision bigint NOT NULL DEFAULT 1 CHECK(revision>0),
    changed_by uuid NOT NULL,
    changed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (tenant_id,branch_id,id),
    FOREIGN KEY (tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id),
    FOREIGN KEY (tenant_id,group_id) REFERENCES academic.learning_group(tenant_id,id),
    FOREIGN KEY (tenant_id,changed_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE INDEX homework_due ON academic.homework(tenant_id,branch_id,due_on,id);
CREATE TABLE academic.homework_completion (
    tenant_id uuid NOT NULL,
    branch_id uuid NOT NULL,
    homework_id uuid NOT NULL,
    enrollment_id uuid NOT NULL,
    completed_at timestamptz,
    completed_by uuid,
    CHECK((completed_at IS NULL)=(completed_by IS NULL)),
    PRIMARY KEY (tenant_id,branch_id,homework_id,enrollment_id),
    FOREIGN KEY (tenant_id,branch_id,homework_id) REFERENCES academic.homework(tenant_id,branch_id,id),
    FOREIGN KEY (tenant_id,enrollment_id) REFERENCES student.enrollment(tenant_id,id),
    FOREIGN KEY (tenant_id,completed_by) REFERENCES iam.membership(tenant_id,id)
);
ALTER TABLE academic.homework ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.homework FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON academic.homework
    USING (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid)
    WITH CHECK (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid);
ALTER TABLE academic.homework_completion ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.homework_completion FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON academic.homework_completion
    USING (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid)
    WITH CHECK (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid);
CREATE ROLE etutor_homework_manager NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA academic TO etutor_homework_manager;
GRANT USAGE ON SCHEMA iam, platform TO etutor_homework_manager;
GRANT EXECUTE ON FUNCTION platform.active_runtime_tenant() TO etutor_homework_manager;
GRANT SELECT (tenant_id,id,issuer,subject,status) ON iam.membership TO etutor_homework_manager;
GRANT SELECT (tenant_id,role_id,membership_id) ON iam.membership_role TO etutor_homework_manager;
GRANT SELECT (tenant_id,role_id,permission_code) ON iam.role_permission TO etutor_homework_manager;
GRANT SELECT (tenant_id,branch_id,membership_id) ON iam.branch_grant TO etutor_homework_manager;
GRANT SELECT (tenant_id,id,branch_id,year_id,code) ON academic.learning_group TO etutor_homework_manager;
GRANT SELECT (tenant_id,id,code,starts_on,ends_on) ON academic.academic_year TO etutor_homework_manager;
GRANT SELECT (tenant_id,branch_id,id,group_id,subject_name) ON academic.teaching_assignment TO etutor_homework_manager;
GRANT USAGE ON SCHEMA student TO etutor_homework_manager;
GRANT SELECT (tenant_id,id,group_id,student_id,starts_on,status) ON student.enrollment TO etutor_homework_manager;
GRANT SELECT (tenant_id,id,legal_name,student_no) ON student.person TO etutor_homework_manager;
GRANT SELECT,INSERT,UPDATE ON academic.homework,academic.homework_completion TO etutor_homework_manager;

CREATE FUNCTION academic.homework_board(actor_issuer text,actor_subject text,target_branch uuid,month_start date,selected uuid) RETURNS jsonb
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
            AND rp.permission_code='academic.homework.manage'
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

    IF selected IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM academic.homework h
        WHERE h.tenant_id=tenant AND h.branch_id=target_branch AND h.id=selected
    ) THEN RAISE EXCEPTION 'Assignment unavailable' USING ERRCODE='23503'; END IF;
    RETURN jsonb_build_object(
        'subjects',coalesce((SELECT jsonb_agg(to_jsonb(subjects) ORDER BY subjects.class,subjects.subject)
            FROM (SELECT DISTINCT g.id AS "groupId",g.code AS class,y.code AS year,a.subject_name AS subject
                FROM academic.teaching_assignment a
                JOIN academic.learning_group g ON g.tenant_id=a.tenant_id AND g.id=a.group_id
                JOIN academic.academic_year y ON y.tenant_id=g.tenant_id AND y.id=g.year_id
                WHERE a.tenant_id=tenant AND a.branch_id=target_branch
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
              AND (h.id=selected OR (h.due_on>=month_start AND h.due_on<month_start+interval '1 month'))),'[]'::jsonb),
        'students',coalesce((SELECT jsonb_agg(jsonb_build_object('id',e.id,'number',p.student_no,
            'name',p.legal_name,'completed',c.completed_at IS NOT NULL) ORDER BY p.legal_name,p.student_no,e.id)
            FROM academic.homework_completion c
            JOIN student.enrollment e ON e.tenant_id=c.tenant_id AND e.id=c.enrollment_id
            JOIN student.person p ON p.tenant_id=e.tenant_id AND p.id=e.student_id
            WHERE c.tenant_id=tenant AND c.branch_id=target_branch AND c.homework_id=selected),'[]'::jsonb));
END;
$$;

CREATE FUNCTION academic.change_homework(actor uuid,site uuid,data jsonb) RETURNS uuid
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
    IF NOT EXISTS (SELECT 1 FROM iam.membership m
        JOIN iam.membership_role mr ON mr.tenant_id=m.tenant_id AND mr.membership_id=m.id
        JOIN iam.role_permission rp ON rp.tenant_id=mr.tenant_id AND rp.role_id=mr.role_id
        JOIN iam.branch_grant b ON b.tenant_id=m.tenant_id AND b.membership_id=m.id
        WHERE m.tenant_id=school AND m.id=actor AND m.status='ACTIVE' AND platform.active_runtime_tenant()
          AND rp.permission_code='academic.homework.manage' AND b.branch_id=site)
    THEN RAISE EXCEPTION 'Permission denied' USING ERRCODE='42501'; END IF;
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
ALTER FUNCTION academic.homework_board(text,text,uuid,date,uuid) OWNER TO etutor_homework_manager;
ALTER FUNCTION academic.change_homework(uuid,uuid,jsonb) OWNER TO etutor_homework_manager;
REVOKE CREATE ON SCHEMA academic FROM etutor_homework_manager;
REVOKE ALL ON FUNCTION academic.homework_board(text,text,uuid,date,uuid),academic.change_homework(uuid,uuid,jsonb) FROM PUBLIC;
