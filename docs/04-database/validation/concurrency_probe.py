"""Disposable CI database only: verify competing transactions using real sessions."""
import subprocess
import time
import uuid

def sql(statement):
    return subprocess.run(["psql", "-X", "-qAt", "-v", "ON_ERROR_STOP=1", "-c", statement],
                          text=True, capture_output=True, check=True).stdout.strip()

def compete(test_id, statement, expected):
    tag = "etutor-race-" + uuid.uuid4().hex
    first = subprocess.Popen(["psql", "-X", "-qAt", "-v", "ON_ERROR_STOP=1"],
                             stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, text=True)
    second = None
    try:
        first.stdin.write("BEGIN;\n" + statement + ";\nSELECT 'READY';\n")
        first.stdin.flush()
        if first.stdout.readline().strip() != "READY":
            raise RuntimeError("First transaction did not reach barrier")
        second = subprocess.Popen(["psql", "-X", "-qAt", "-v", "ON_ERROR_STOP=1",
                                   "-c", "SET application_name='" + tag + "'; SET statement_timeout='15s'; SET lock_timeout='12s'; " + statement],
                                  stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                                  env=__import__("os").environ | {"PGAPPNAME": tag})
        deadline = time.monotonic() + 8
        while time.monotonic() < deadline:
            if second.poll() is not None:
                raise RuntimeError("Competitor exited before lock barrier: " + second.communicate()[1])
            if sql("SELECT count(*) FROM pg_stat_activity WHERE application_name='" + tag + "' AND wait_event_type='Lock'") == "1":
                break
            time.sleep(0.1)
        else:
            raise RuntimeError("Competitor never reached lock barrier")
        first.stdin.write("COMMIT;\n\\q\n")
        first.stdin.flush()
        first.wait(timeout=10)
        if first.returncode:
            raise RuntimeError(first.stderr.read())
        _, err = second.communicate(timeout=20)
        if second.returncode == 0 or expected not in err:
            raise RuntimeError("Unexpected competing transaction outcome: " + err)
        print("PASS: DB-T" + str(test_id), flush=True)
    finally:
        for process in (first, second):
            if process is not None and process.poll() is None:
                process.kill()
                process.communicate()

if __name__ == "__main__":
    tenant = str(uuid.uuid4())
    branch = str(uuid.uuid4())
    sql(f"INSERT INTO platform.tenant(id,slug,display_name,status) VALUES('{tenant}','race-{tenant}','Race fixture','ACTIVE')")
    # Unique branch code, distinct generated primary keys, same tenant.
    compete(744, f"INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES('{tenant}',gen_random_uuid(),'RACE','Race','ACTIVE')",
            "duplicate key value violates unique constraint")
    if sql(f"SELECT count(*) FROM institution.branch WHERE tenant_id='{tenant}' AND code='RACE'") != "1":
        raise RuntimeError("Expected exactly one committed branch")
    print("PASS: DB-T745 committed row cardinality", flush=True)
