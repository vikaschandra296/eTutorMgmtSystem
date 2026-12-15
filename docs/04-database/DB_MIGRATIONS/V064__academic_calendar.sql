CREATE TABLE academic.calendar_entry (
    tenant_id uuid NOT NULL,
    branch_id uuid NOT NULL,
    id uuid NOT NULL DEFAULT gen_random_uuid(),
    year_id uuid NOT NULL,
    category text NOT NULL CHECK (category IN ('HOLIDAY','CLOSURE','EVENT')),
    title text NOT NULL CHECK (length(btrim(title)) BETWEEN 1 AND 120),
    starts_on date NOT NULL,
    ends_on date NOT NULL CHECK (ends_on>=starts_on),
    description text NOT NULL CHECK (length(description)<=500),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision>0),
    cancelled boolean NOT NULL DEFAULT false,
    changed_by uuid NOT NULL,
    changed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY (tenant_id,branch_id,id),
    FOREIGN KEY (tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id),
    FOREIGN KEY (tenant_id,year_id) REFERENCES academic.academic_year(tenant_id,id),
    FOREIGN KEY (tenant_id,changed_by) REFERENCES iam.membership(tenant_id,id)
);
CREATE INDEX calendar_entry_month ON academic.calendar_entry (tenant_id,branch_id,starts_on,ends_on);
ALTER TABLE academic.calendar_entry ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.calendar_entry FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON academic.calendar_entry
    USING (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid)
    WITH CHECK (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid);

CREATE ROLE etutor_calendar_manager NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA academic TO etutor_calendar_manager;
GRANT USAGE ON SCHEMA iam, platform TO etutor_calendar_manager;
GRANT EXECUTE ON FUNCTION platform.active_runtime_tenant() TO etutor_calendar_manager;
GRANT SELECT (tenant_id,id,issuer,subject,status) ON iam.membership TO etutor_calendar_manager;
GRANT SELECT (tenant_id,role_id,membership_id) ON iam.membership_role TO etutor_calendar_manager;
GRANT SELECT (tenant_id,role_id,permission_code) ON iam.role_permission TO etutor_calendar_manager;
GRANT SELECT (tenant_id,branch_id,membership_id) ON iam.branch_grant TO etutor_calendar_manager;
GRANT SELECT (tenant_id,id,code,starts_on,ends_on) ON academic.academic_year TO etutor_calendar_manager;
GRANT SELECT,INSERT,UPDATE ON academic.calendar_entry TO etutor_calendar_manager;

CREATE FUNCTION academic.calendar_month(actor_issuer text,actor_subject text,target_branch uuid,month_start date)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    tenant uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    viewer uuid;
BEGIN
    SELECT m.id INTO viewer FROM iam.membership m
    WHERE m.tenant_id=tenant AND m.issuer=actor_issuer AND m.subject=actor_subject
      AND m.status='ACTIVE' AND platform.active_runtime_tenant()
      AND EXISTS (SELECT 1 FROM iam.membership_role mr JOIN iam.role_permission rp
                    ON rp.tenant_id=mr.tenant_id AND rp.role_id=mr.role_id
                  WHERE mr.tenant_id=m.tenant_id AND mr.membership_id=m.id
                    AND rp.permission_code='academic.calendar.manage');
    IF NOT FOUND THEN RAISE EXCEPTION 'Calendar permission required' USING ERRCODE='42501'; END IF;
    IF NOT EXISTS (SELECT 1 FROM iam.branch_grant b
                  WHERE b.tenant_id=tenant AND b.membership_id=viewer AND b.branch_id=target_branch)
    THEN RAISE EXCEPTION 'Branch unavailable' USING ERRCODE='23503'; END IF;

    RETURN jsonb_build_object(
        'years',coalesce((SELECT jsonb_agg(jsonb_build_object('id',y.id,'code',y.code,
            'start',y.starts_on,'end',y.ends_on) ORDER BY y.starts_on DESC,y.code)
            FROM academic.academic_year y WHERE y.tenant_id=tenant
              AND y.starts_on<month_start+interval '1 month' AND y.ends_on>=month_start),'[]'::jsonb),
        'entries',coalesce((SELECT jsonb_agg(jsonb_build_object('id',e.id,'yearId',e.year_id,
            'category',e.category,'title',e.title,'start',e.starts_on,'end',e.ends_on,
            'description',e.description,'revision',e.revision,'cancelled',e.cancelled)
            ORDER BY e.starts_on,e.title,e.id)
            FROM academic.calendar_entry e WHERE e.tenant_id=tenant AND e.branch_id=target_branch
              AND e.starts_on<month_start+interval '1 month' AND e.ends_on>=month_start),'[]'::jsonb));
END;
$$;

CREATE FUNCTION academic.save_calendar_entry(actor uuid,site uuid,target uuid,expected bigint,
    school_year uuid,entry_category text,entry_title text,first_day date,last_day date,notes text,cancel_entry boolean)
RETURNS TABLE(id uuid, revision bigint) LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    tenant uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM iam.membership m
        JOIN iam.membership_role mr ON mr.tenant_id=m.tenant_id AND mr.membership_id=m.id
        JOIN iam.role_permission rp ON rp.tenant_id=mr.tenant_id AND rp.role_id=mr.role_id
        JOIN iam.branch_grant bg ON bg.tenant_id=m.tenant_id AND bg.membership_id=m.id
        WHERE m.tenant_id=tenant AND m.id=actor AND m.status='ACTIVE' AND platform.active_runtime_tenant()
          AND rp.permission_code='academic.calendar.manage' AND bg.branch_id=site)
    THEN RAISE EXCEPTION 'Calendar permission required' USING ERRCODE='42501'; END IF;

    IF NOT cancel_entry AND NOT EXISTS (SELECT 1 FROM academic.academic_year y
        WHERE y.tenant_id=tenant AND y.id=school_year AND first_day>=y.starts_on AND last_day<=y.ends_on)
    THEN RAISE EXCEPTION 'Date range outside academic year' USING ERRCODE='23503'; END IF;

    IF target IS NULL THEN
        RETURN QUERY INSERT INTO academic.calendar_entry AS e
            (tenant_id,branch_id,year_id,category,title,starts_on,ends_on,description,changed_by)
            VALUES(tenant,site,school_year,entry_category,entry_title,first_day,last_day,notes,actor)
            RETURNING e.id,e.revision;
    ELSIF cancel_entry THEN
        RETURN QUERY UPDATE academic.calendar_entry AS e
            SET cancelled=true,revision=e.revision+1,changed_by=actor,changed_at=clock_timestamp()
            WHERE e.tenant_id=tenant AND e.branch_id=site AND e.id=target
              AND e.revision=expected AND NOT e.cancelled RETURNING e.id,e.revision;
    ELSE
        RETURN QUERY UPDATE academic.calendar_entry AS e
            SET year_id=school_year,category=entry_category,title=entry_title,starts_on=first_day,
                ends_on=last_day,description=notes,revision=e.revision+1,changed_by=actor,changed_at=clock_timestamp()
            WHERE e.tenant_id=tenant AND e.branch_id=site AND e.id=target
              AND e.revision=expected AND NOT e.cancelled RETURNING e.id,e.revision;
    END IF;
    IF NOT FOUND THEN RAISE EXCEPTION 'Calendar entry changed or unavailable' USING ERRCODE='23505'; END IF;
END;
$$;
ALTER FUNCTION academic.calendar_month(text,text,uuid,date) OWNER TO etutor_calendar_manager;
ALTER FUNCTION academic.save_calendar_entry(uuid,uuid,uuid,bigint,uuid,text,text,date,date,text,boolean)
    OWNER TO etutor_calendar_manager;
REVOKE CREATE ON SCHEMA academic FROM etutor_calendar_manager;
REVOKE ALL ON FUNCTION academic.calendar_month(text,text,uuid,date),
    academic.save_calendar_entry(uuid,uuid,uuid,bigint,uuid,text,text,date,date,text,boolean) FROM PUBLIC;
