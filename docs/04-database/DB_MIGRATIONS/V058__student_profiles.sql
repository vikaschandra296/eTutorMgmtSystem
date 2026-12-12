CREATE TABLE student.branch_profile (
    tenant_id uuid NOT NULL, branch_id uuid NOT NULL, student_id uuid NOT NULL,
    preferred_name text NOT NULL CHECK (length(preferred_name)<=100),
    guardian_name text NOT NULL CHECK (length(guardian_name)<=150),
    guardian_phone text NOT NULL CHECK (guardian_phone='' OR guardian_phone ~ '^[+]?[0-9]{7,15}$'),
    revision bigint NOT NULL CHECK (revision>0),
    updated_by uuid NOT NULL, updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (tenant_id,branch_id,student_id),
    FOREIGN KEY (tenant_id,student_id) REFERENCES student.person(tenant_id,id),
    FOREIGN KEY (tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id),
    FOREIGN KEY (tenant_id,updated_by) REFERENCES iam.membership(tenant_id,id)
);
ALTER TABLE student.branch_profile ENABLE ROW LEVEL SECURITY;
ALTER TABLE student.branch_profile FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON student.branch_profile
    USING (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid)
    WITH CHECK (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid);

CREATE ROLE etutor_profile_manager NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA student TO etutor_profile_manager;
GRANT USAGE ON SCHEMA iam, platform TO etutor_profile_manager;
GRANT EXECUTE ON FUNCTION platform.active_runtime_tenant() TO etutor_profile_manager;
GRANT SELECT (tenant_id,id,issuer,subject,status) ON iam.membership TO etutor_profile_manager;
GRANT SELECT (tenant_id,role_id,membership_id) ON iam.membership_role TO etutor_profile_manager;
GRANT SELECT (tenant_id,role_id,permission_code) ON iam.role_permission TO etutor_profile_manager;
GRANT SELECT (tenant_id,branch_id,membership_id) ON iam.branch_grant TO etutor_profile_manager;
GRANT USAGE ON SCHEMA student, academic TO etutor_profile_manager;
GRANT SELECT (tenant_id,id,legal_name,student_no) ON student.person TO etutor_profile_manager;
GRANT SELECT (tenant_id,id,student_id,group_id,starts_on,status) ON student.enrollment TO etutor_profile_manager;
GRANT SELECT (tenant_id,id,branch_id) ON academic.learning_group TO etutor_profile_manager;
GRANT SELECT, INSERT, UPDATE ON student.branch_profile TO etutor_profile_manager;

CREATE FUNCTION student.find_profiles(actor_issuer text,actor_subject text,target_branch uuid,
    search_term text,after_id uuid,target_id uuid) RETURNS jsonb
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


    RETURN (
        SELECT coalesce(jsonb_agg(entry ORDER BY id),'[]'::jsonb) FROM (
            SELECT p.id, jsonb_build_object('studentId',p.id,'studentNo',p.student_no,
                'legalName',p.legal_name,'preferredName',coalesce(b.preferred_name,''),
                'startsOn',e.starts_on,'status',e.status) ||
                CASE WHEN target_id IS NULL THEN '{}'::jsonb ELSE jsonb_build_object(
                    'enrollmentId',e.id,'groupId',e.group_id,'revision',coalesce(b.revision,0),
                    'guardianName',coalesce(b.guardian_name,''),'guardianPhone',coalesce(b.guardian_phone,'')) END AS entry
            FROM student.person p
            JOIN LATERAL (
                SELECT en.id,en.starts_on,en.status,en.group_id FROM student.enrollment en
                JOIN academic.learning_group g ON g.tenant_id=en.tenant_id AND g.id=en.group_id
                WHERE en.tenant_id=p.tenant_id AND en.student_id=p.id AND g.branch_id=target_branch
                ORDER BY en.starts_on DESC,en.id DESC LIMIT 1
            ) e ON true
            LEFT JOIN student.branch_profile b ON b.tenant_id=p.tenant_id AND b.branch_id=target_branch AND b.student_id=p.id
            WHERE p.tenant_id=tenant AND (after_id IS NULL OR p.id>after_id)
              AND (p.id=target_id OR (target_id IS NULL AND length(btrim(search_term)) BETWEEN 1 AND 200 AND
                (strpos(lower(p.student_no),lower(search_term))>0 OR strpos(lower(p.legal_name),lower(search_term))>0
                 OR strpos(lower(b.preferred_name),lower(search_term))>0)))
            ORDER BY p.id LIMIT 21
        ) matches
    );
END;
$$;

CREATE FUNCTION student.save_profile(member_id uuid,target_branch uuid,target_id uuid,
    expected_revision bigint,new_name text,new_guardian text,new_phone text) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    tenant uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    next_revision bigint;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM iam.membership m
        JOIN iam.membership_role mr ON mr.tenant_id=m.tenant_id AND mr.membership_id=m.id
        JOIN iam.role_permission rp ON rp.tenant_id=mr.tenant_id AND rp.role_id=mr.role_id
        JOIN iam.branch_grant bg ON bg.tenant_id=m.tenant_id AND bg.membership_id=m.id
        WHERE m.tenant_id=tenant AND m.id=member_id AND m.status='ACTIVE' AND platform.active_runtime_tenant()
          AND rp.permission_code='admission.application.enroll' AND bg.branch_id=target_branch
    ) THEN RAISE EXCEPTION 'Permission denied' USING ERRCODE='42501'; END IF;
    IF NOT EXISTS (
        SELECT 1 FROM student.enrollment e JOIN academic.learning_group g ON g.tenant_id=e.tenant_id AND g.id=e.group_id
        WHERE e.tenant_id=tenant AND e.student_id=target_id AND g.branch_id=target_branch
    ) THEN RAISE EXCEPTION 'Student unavailable' USING ERRCODE='23503'; END IF;
    IF expected_revision=0 THEN
        INSERT INTO student.branch_profile(tenant_id,branch_id,student_id,preferred_name,guardian_name,guardian_phone,revision,updated_by)
        VALUES(tenant,target_branch,target_id,new_name,new_guardian,new_phone,1,member_id);
        RETURN 1;
    END IF;
    UPDATE student.branch_profile SET preferred_name=new_name,guardian_name=new_guardian,guardian_phone=new_phone,
        revision=revision+1,updated_by=member_id,updated_at=clock_timestamp()
    WHERE tenant_id=tenant AND branch_id=target_branch AND student_id=target_id AND revision=expected_revision
    RETURNING revision INTO next_revision;
    IF NOT FOUND THEN RAISE EXCEPTION 'Stale profile' USING ERRCODE='23505'; END IF;
    RETURN next_revision;
END;
$$;
ALTER FUNCTION student.find_profiles(text,text,uuid,text,uuid,uuid) OWNER TO etutor_profile_manager;
ALTER FUNCTION student.save_profile(uuid,uuid,uuid,bigint,text,text,text) OWNER TO etutor_profile_manager;
REVOKE CREATE ON SCHEMA student FROM etutor_profile_manager;
REVOKE ALL ON FUNCTION student.find_profiles(text,text,uuid,text,uuid,uuid),
    student.save_profile(uuid,uuid,uuid,bigint,text,text,text) FROM PUBLIC;
