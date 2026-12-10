-- Candidate migration: immediate occupancy invariant; conversion must release/commit hold first.
CREATE ROLE etutor_capacity_guard_owner NOLOGIN NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOINHERIT;
CREATE TABLE academic.capacity_guard (
 tenant_id uuid NOT NULL, group_id uuid NOT NULL, revision bigint NOT NULL DEFAULT 0,
 PRIMARY KEY(tenant_id,group_id),
 FOREIGN KEY(tenant_id,group_id) REFERENCES academic.learning_group(tenant_id,id) ON DELETE CASCADE
);
ALTER TABLE academic.capacity_guard ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.capacity_guard FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_scope ON academic.capacity_guard USING (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid) WITH CHECK (tenant_id=nullif(current_setting('app.tenant_id',true),'')::uuid);
GRANT USAGE,CREATE ON SCHEMA academic TO etutor_capacity_guard_owner;
GRANT USAGE ON SCHEMA admission,student TO etutor_capacity_guard_owner;
GRANT SELECT ON academic.learning_group,admission.seat_reservation,student.enrollment TO etutor_capacity_guard_owner;
GRANT SELECT,INSERT,UPDATE ON academic.capacity_guard TO etutor_capacity_guard_owner;
CREATE FUNCTION academic.assert_group_capacity(t uuid,g uuid) RETURNS void
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE lim integer; occupied bigint;
BEGIN
 IF t IS DISTINCT FROM nullif(current_setting('app.tenant_id',true),'')::uuid THEN
  RAISE EXCEPTION 'Capacity tenant context mismatch' USING ERRCODE='42501';
 END IF;
 INSERT INTO academic.capacity_guard(tenant_id,group_id,revision) VALUES(t,g,1)
 ON CONFLICT(tenant_id,group_id) DO UPDATE SET revision=academic.capacity_guard.revision+1;
 SELECT capacity INTO STRICT lim FROM academic.learning_group WHERE tenant_id=t AND id=g;
 SELECT (SELECT count(*) FROM student.enrollment WHERE tenant_id=t AND group_id=g AND status='ACTIVE')
      + (SELECT count(*) FROM admission.seat_reservation WHERE tenant_id=t AND group_id=g AND status='HELD' AND expires_at>transaction_timestamp()) INTO occupied;
 IF occupied>lim THEN RAISE EXCEPTION 'Learning group capacity exceeded' USING ERRCODE='23514'; END IF;
END $$;
CREATE FUNCTION academic.check_capacity_mutation() RETURNS trigger
 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE g uuid;
BEGIN
 IF TG_OP='UPDATE' AND NEW.tenant_id IS DISTINCT FROM OLD.tenant_id THEN
  RAISE EXCEPTION 'Cannot change capacity tenant' USING ERRCODE='23514';
 END IF;
 IF TG_TABLE_SCHEMA='academic' THEN
  PERFORM academic.assert_group_capacity(NEW.tenant_id,NEW.id);
 ELSIF TG_OP='UPDATE' THEN
  FOR g IN SELECT DISTINCT x FROM unnest(ARRAY[OLD.group_id,NEW.group_id]) AS u(x) ORDER BY x LOOP
   PERFORM academic.assert_group_capacity(NEW.tenant_id,g);
  END LOOP;
 ELSE
  PERFORM academic.assert_group_capacity(NEW.tenant_id,NEW.group_id);
 END IF;
 RETURN NEW;
END $$;
-- Reject pre-existing overbooking before enabling enforcement.
DO $$
BEGIN
 IF EXISTS(SELECT 1 FROM academic.learning_group g WHERE g.capacity <
 (SELECT count(*) FROM student.enrollment e WHERE e.tenant_id=g.tenant_id AND e.group_id=g.id AND e.status='ACTIVE')+
 (SELECT count(*) FROM admission.seat_reservation r WHERE r.tenant_id=g.tenant_id AND r.group_id=g.id AND r.status='HELD' AND r.expires_at>transaction_timestamp()))
 THEN RAISE EXCEPTION 'Existing group over capacity' USING ERRCODE='23514'; END IF;
END $$;
CREATE TRIGGER capacity_enrollment AFTER INSERT OR UPDATE ON student.enrollment FOR EACH ROW EXECUTE FUNCTION academic.check_capacity_mutation();
CREATE TRIGGER capacity_reservation AFTER INSERT OR UPDATE ON admission.seat_reservation FOR EACH ROW EXECUTE FUNCTION academic.check_capacity_mutation();
CREATE TRIGGER capacity_reduction AFTER UPDATE OF capacity ON academic.learning_group FOR EACH ROW EXECUTE FUNCTION academic.check_capacity_mutation();
ALTER FUNCTION academic.assert_group_capacity(uuid,uuid) OWNER TO etutor_capacity_guard_owner;
ALTER FUNCTION academic.check_capacity_mutation() OWNER TO etutor_capacity_guard_owner;
REVOKE CREATE ON SCHEMA academic FROM etutor_capacity_guard_owner;
REVOKE ALL ON FUNCTION academic.assert_group_capacity(uuid,uuid),academic.check_capacity_mutation() FROM PUBLIC;

-- A committed hold must originate from an unexpired held reservation.
CREATE FUNCTION admission.check_reservation_commit() RETURNS trigger
 LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
 IF NEW.status='COMMITTED' THEN
  IF TG_OP='INSERT' THEN
   RAISE EXCEPTION 'Reservation must be held before conversion' USING ERRCODE='23514';
  END IF;
  IF OLD.status='COMMITTED' THEN
   IF NEW IS DISTINCT FROM OLD THEN
    RAISE EXCEPTION 'Committed reservation is immutable' USING ERRCODE='23514';
   END IF;
  ELSIF OLD.status<>'HELD' OR OLD.expires_at<=clock_timestamp()
      OR NEW.expires_at IS DISTINCT FROM OLD.expires_at
      OR NEW.group_id IS DISTINCT FROM OLD.group_id
      OR NEW.application_id IS DISTINCT FROM OLD.application_id
      OR NEW.tenant_id IS DISTINCT FROM OLD.tenant_id THEN
   RAISE EXCEPTION 'Reservation is not eligible for conversion' USING ERRCODE='23514';
  END IF;
 ELSIF TG_OP='UPDATE' AND OLD.status='COMMITTED' THEN
  RAISE EXCEPTION 'Committed reservation is immutable' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER reservation_commit_guard BEFORE INSERT OR UPDATE ON admission.seat_reservation
 FOR EACH ROW EXECUTE FUNCTION admission.check_reservation_commit();

-- Enrollment linked to an application must atomically consume that application's
-- valid hold. Direct (unlinked) enrollments remain subject to capacity enforcement.
CREATE FUNCTION admission.require_committed_enrollment() RETURNS trigger
 LANGUAGE plpgsql SET search_path=pg_catalog AS $$
DECLARE reservation_status text;
BEGIN
 IF NEW.status='ACTIVE' AND NEW.application_id IS NOT NULL THEN
  SELECT r.status INTO reservation_status
    FROM admission.seat_reservation r
   WHERE r.tenant_id=NEW.tenant_id AND r.application_id=NEW.application_id
     AND r.group_id=NEW.group_id FOR UPDATE;
  IF reservation_status IS DISTINCT FROM 'COMMITTED' THEN
   RAISE EXCEPTION 'Application enrollment requires committed reservation' USING ERRCODE='23514';
  END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER enrollment_reservation_guard BEFORE INSERT OR UPDATE ON student.enrollment
 FOR EACH ROW EXECUTE FUNCTION admission.require_committed_enrollment();

-- Validate the final transaction state, not just the intermediate UPDATE.
-- This permits a hold to become COMMITTED before its enrollment is inserted,
-- but rejects a transaction that tries to commit without the matching enrollment.
CREATE FUNCTION admission.require_committed_enrollment_link() RETURNS trigger
 LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
 IF NEW.status='COMMITTED' AND NOT EXISTS (
  SELECT 1 FROM student.enrollment e
  WHERE e.tenant_id=NEW.tenant_id AND e.application_id=NEW.application_id
    AND e.group_id=NEW.group_id AND e.status='ACTIVE'
 ) THEN
  RAISE EXCEPTION 'Committed reservation requires active application enrollment'
   USING ERRCODE='23514';
 END IF;
 RETURN NULL;
END $$;
CREATE CONSTRAINT TRIGGER commit_linkage_guard
 AFTER INSERT OR UPDATE ON admission.seat_reservation
 DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
 EXECUTE FUNCTION admission.require_committed_enrollment_link();
