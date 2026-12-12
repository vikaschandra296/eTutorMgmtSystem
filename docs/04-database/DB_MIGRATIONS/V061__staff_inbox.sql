CREATE TABLE integration.notice_state (
    tenant_id uuid NOT NULL, branch_id uuid NOT NULL, member_id uuid NOT NULL,
    notice_key text NOT NULL, is_read boolean NOT NULL, remind_on date,
    changed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
    PRIMARY KEY(tenant_id,branch_id,member_id,notice_key),
    FOREIGN KEY(tenant_id,branch_id) REFERENCES institution.branch(tenant_id,id),
    FOREIGN KEY(tenant_id,member_id) REFERENCES iam.membership(tenant_id,id)
);
ALTER TABLE integration.notice_state ENABLE ROW LEVEL SECURITY;
ALTER TABLE integration.notice_state FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON integration.notice_state
    USING (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid)
    WITH CHECK (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid);

CREATE ROLE etutor_inbox NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
GRANT USAGE, CREATE ON SCHEMA integration TO etutor_inbox;
GRANT USAGE ON SCHEMA iam, platform TO etutor_inbox;
GRANT EXECUTE ON FUNCTION platform.active_runtime_tenant() TO etutor_inbox;
GRANT SELECT (tenant_id,id,issuer,subject,status) ON iam.membership TO etutor_inbox;
GRANT SELECT (tenant_id,role_id,membership_id) ON iam.membership_role TO etutor_inbox;
GRANT SELECT (tenant_id,role_id,permission_code) ON iam.role_permission TO etutor_inbox;
GRANT SELECT (tenant_id,branch_id,membership_id) ON iam.branch_grant TO etutor_inbox;
GRANT USAGE ON SCHEMA student, academic, finance, admission TO etutor_inbox;
GRANT SELECT (tenant_id,id,enrollment_id,currency) ON finance.fee_account TO etutor_inbox;
GRANT SELECT (tenant_id,id,group_id,student_id) ON student.enrollment TO etutor_inbox;
GRANT SELECT (tenant_id,id,branch_id) ON academic.learning_group TO etutor_inbox;
GRANT SELECT (tenant_id,id,account_id,amount,due_on) ON finance.demand TO etutor_inbox;
GRANT SELECT (tenant_id,account_id,demand_id,amount) ON finance.allocation TO etutor_inbox;
GRANT SELECT (tenant_id,id,account_id,amount,currency,status) ON finance.payment TO etutor_inbox;
GRANT SELECT (tenant_id,payment_id,branch_id,approved_at,recorded_by) ON finance.offline_collection TO etutor_inbox;
GRANT SELECT (tenant_id,id,payment_id,receipt_no) ON finance.receipt TO etutor_inbox;

GRANT SELECT (tenant_id,account_id,demand_id,state,amount) ON finance.fee_relief TO etutor_inbox;
GRANT SELECT (tenant_id,id,student_no,legal_name) ON student.person TO etutor_inbox;
GRANT SELECT (tenant_id,enrollment_id,day_on,mark,revision) ON student.daily_mark TO etutor_inbox;
GRANT SELECT (tenant_id,id,branch_id,application_no,status,version) ON admission.application TO etutor_inbox;
GRANT SELECT,INSERT,UPDATE ON integration.notice_state TO etutor_inbox;

-- Rebuild the current reminders from authoritative records. A correction removes the old notice.
CREATE FUNCTION integration.staff_notices(school uuid,site uuid,viewer uuid,today date)
RETURNS TABLE(k text,kind text,priority integer,sort_day date,details jsonb)
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
    WITH rights AS (
        SELECT DISTINCT rp.permission_code AS code FROM iam.membership_role mr
        JOIN iam.role_permission rp ON rp.tenant_id=mr.tenant_id AND rp.role_id=mr.role_id
        WHERE mr.tenant_id=school AND mr.membership_id=viewer
    ), dues AS (
        SELECT d.id,d.account_id,d.due_on,f.currency,p.student_no,
            d.amount-coalesce((SELECT sum(a.amount) FROM finance.allocation a
                WHERE a.tenant_id=school AND a.account_id=f.id AND a.demand_id=d.id),0)
              -coalesce((SELECT sum(x.amount) FROM finance.fee_relief x
                WHERE x.tenant_id=school AND x.account_id=f.id AND x.demand_id=d.id AND x.state='APPROVED'),0) AS balance
        FROM finance.demand d JOIN finance.fee_account f ON f.tenant_id=d.tenant_id AND f.id=d.account_id
        JOIN student.enrollment e ON e.tenant_id=f.tenant_id AND e.id=f.enrollment_id
        JOIN academic.learning_group g ON g.tenant_id=e.tenant_id AND g.id=e.group_id
        JOIN student.person p ON p.tenant_id=e.tenant_id AND p.id=e.student_id
        WHERE d.tenant_id=school AND g.branch_id=site
          AND EXISTS (SELECT 1 FROM rights WHERE code='finance.offline_collection.approve_allocation')
    ), fees AS (
        SELECT *,CASE WHEN due_on<today THEN 'OVERDUE' WHEN due_on=today THEN 'DUE_TODAY'
            WHEN due_on<=today+7 THEN 'DUE_SOON' ELSE 'UPCOMING' END AS phase FROM dues WHERE balance>0
    )
    SELECT concat('F:',id,':',due_on,':',phase,':',balance),'FEES',CASE phase WHEN 'UPCOMING' THEN 6 ELSE 1 END,
        due_on,jsonb_build_object('studentNo',student_no,'dueOn',due_on,'status',phase,
        'demandId',id,'feeAccountId',account_id,'outstanding',balance::text,'currency',currency) FROM fees
    UNION ALL
    SELECT concat('P:',r.id),'PAYMENT',3,today-(c.approved_at::date-today),
        jsonb_build_object('paymentId',p.id,'feeAccountId',p.account_id,'receiptNumber',r.receipt_no,
            'amount',p.amount::text,'currency',p.currency,'approvedAt',c.approved_at)
    FROM finance.offline_collection c JOIN finance.payment p ON p.tenant_id=c.tenant_id AND p.id=c.payment_id
    JOIN finance.receipt r ON r.tenant_id=c.tenant_id AND r.payment_id=p.id
    WHERE c.tenant_id=school AND c.branch_id=site AND p.status='SETTLED'
      AND (EXISTS (SELECT 1 FROM rights WHERE code='finance.offline_collection.approve_allocation')
        OR (c.recorded_by=viewer AND EXISTS (SELECT 1 FROM rights WHERE code='finance.offline_collection.record')))
    UNION ALL
    SELECT concat('A:',e.id,':',m.day_on,':',m.revision),'ABSENCE',2,today-(m.day_on-today),
        jsonb_build_object('studentNo',p.student_no,'legalName',p.legal_name,'groupId',g.id,'absentOn',m.day_on)
    FROM student.daily_mark m JOIN student.enrollment e ON e.tenant_id=m.tenant_id AND e.id=m.enrollment_id
    JOIN academic.learning_group g ON g.tenant_id=e.tenant_id AND g.id=e.group_id
    JOIN student.person p ON p.tenant_id=e.tenant_id AND p.id=e.student_id
    WHERE m.tenant_id=school AND g.branch_id=site AND m.mark='ABSENT'
      AND EXISTS (SELECT 1 FROM rights WHERE code='admission.application.enroll')
    UNION ALL
    SELECT concat('D:',a.id,':',a.version,':',a.status),'ADMISSION',4,today,
        jsonb_build_object('applicationNo',a.application_no,'status',a.status,'version',a.version)
    FROM admission.application a WHERE a.tenant_id=school AND a.branch_id=site
      AND EXISTS (SELECT 1 FROM rights WHERE code='admission.application.enroll');
$$;

CREATE FUNCTION integration.staff_inbox(actor_issuer text,actor_subject text,site uuid,
    category text,action_name text,target_key text,page_start integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
    school uuid := nullif(current_setting('app.tenant_id',true),'')::uuid;
    viewer uuid;
    today date := (statement_timestamp() AT TIME ZONE 'Asia/Kolkata')::date;
BEGIN
    SELECT m.id INTO viewer FROM iam.membership m
    WHERE m.tenant_id=school AND m.issuer=actor_issuer AND m.subject=actor_subject
        AND m.status='ACTIVE' AND platform.active_runtime_tenant();
    IF NOT FOUND THEN RAISE EXCEPTION 'Active membership required' USING ERRCODE='42501'; END IF;
    IF NOT EXISTS (SELECT 1 FROM iam.branch_grant b WHERE b.tenant_id=school
        AND b.membership_id=viewer AND b.branch_id=site) THEN
        RAISE EXCEPTION 'Branch unavailable' USING ERRCODE='23503';
    END IF;

    IF action_name IN ('READ','UNREAD','SNOOZE') THEN
        IF NOT EXISTS (SELECT 1 FROM integration.staff_notices(school,site,viewer,today) n
            WHERE n.k=target_key) THEN RAISE EXCEPTION 'Notice unavailable' USING ERRCODE='23503'; END IF;
        INSERT INTO integration.notice_state(tenant_id,branch_id,member_id,notice_key,is_read,remind_on)
        VALUES(school,site,viewer,target_key,action_name='READ',CASE WHEN action_name='SNOOZE' THEN today+1 END)
        ON CONFLICT (tenant_id,branch_id,member_id,notice_key) DO UPDATE
        SET is_read=excluded.is_read,remind_on=excluded.remind_on,changed_at=clock_timestamp();
    END IF;

    RETURN (
        WITH feed AS (
            SELECT n.*,coalesce(s.is_read,false) AS seen,coalesce(s.remind_on>today,false) AS asleep
            FROM integration.staff_notices(school,site,viewer,today) n
            LEFT JOIN integration.notice_state s ON s.tenant_id=school AND s.branch_id=site
                AND s.member_id=viewer AND s.notice_key=n.k
        ), filtered AS (
            SELECT * FROM feed WHERE CASE category
                WHEN 'SNOOZED' THEN asleep WHEN 'UNREAD' THEN NOT asleep AND NOT seen
                WHEN 'ALL' THEN NOT asleep ELSE NOT asleep AND kind=category END
        )
        SELECT jsonb_build_object('unread',(SELECT count(*) FROM feed WHERE NOT seen AND NOT asleep),
            'total',(SELECT count(*) FROM filtered),'items',coalesce((SELECT jsonb_agg(
                details || jsonb_build_object('key',k,'kind',kind,'seen',seen,'snoozed',asleep)
                ORDER BY seen,priority,sort_day,k)
                FROM (SELECT * FROM filtered ORDER BY seen,priority,sort_day,k LIMIT 25 OFFSET page_start) page),'[]'::jsonb))
    );
END;
$$;
ALTER FUNCTION integration.staff_notices(uuid,uuid,uuid,date) OWNER TO etutor_inbox;
ALTER FUNCTION integration.staff_inbox(text,text,uuid,text,text,text,integer) OWNER TO etutor_inbox;
REVOKE CREATE ON SCHEMA integration FROM etutor_inbox;
REVOKE ALL ON FUNCTION integration.staff_notices(uuid,uuid,uuid,date),
    integration.staff_inbox(text,text,uuid,text,text,text,integer) FROM PUBLIC;
