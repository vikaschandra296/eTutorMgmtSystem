import os
import uuid
import threading
from concurrent.futures import ThreadPoolExecutor
import psycopg

def uid():
    return uuid.uuid4()

def connect():
    return psycopg.connect(connect_timeout=10)

def race(kinds, reverse=False):
    t,b,y,p,g = [uid() for _ in range(5)]
    students, apps = [uid(),uid()], [uid(),uid()]
    def context(c):
        c.execute("SELECT set_config('app.tenant_id',%s,true)", (str(t),))
        c.execute("SET LOCAL statement_timeout='15s'")
    with connect() as c:
        context(c)
        c.execute("INSERT INTO platform.tenant(id,slug,display_name,status) VALUES(%s,%s,'Synthetic','ACTIVE')",(t,'race-'+t.hex))
        c.execute("INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES(%s,%s,'MAIN','Main','ACTIVE')",(t,b))
        c.execute("INSERT INTO academic.academic_year(tenant_id,id,code,starts_on,ends_on,status) VALUES(%s,%s,'Y1','2027-01-01','2027-12-31','ACTIVE')",(t,y))
        c.execute("INSERT INTO academic.program(tenant_id,id,code,name,kind) VALUES(%s,%s,'P1','Program','SCHOOL')",(t,p))
        c.execute("INSERT INTO academic.learning_group(tenant_id,id,branch_id,year_id,program_id,code,capacity) VALUES(%s,%s,%s,%s,%s,'G1',1)",(t,g,b,y,p))
        for i in range(2):
            c.execute("INSERT INTO student.person(tenant_id,id,student_no,legal_name) VALUES(%s,%s,%s,'Synthetic')",(t,students[i],str(i)))
            c.execute("INSERT INTO admission.application(tenant_id,id,branch_id,group_id,application_no,applicant_name,status) VALUES(%s,%s,%s,%s,%s,'Synthetic','APPROVED')",(t,apps[i],b,g,str(i)))
    barrier = threading.Barrier(2, timeout=10)
    def compete(i):
        try:
            with connect() as c:
                context(c)
                barrier.wait()
                if kinds[i]=='enrollment':
                    c.execute("INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,starts_on,status) VALUES(%s,%s,%s,%s,'2027-01-01','ACTIVE')",(t,uid(),students[i],g))
                else:
                    c.execute("INSERT INTO admission.seat_reservation(tenant_id,application_id,group_id,status,expires_at) VALUES(%s,%s,%s,'HELD',now()+interval '1 hour')",(t,apps[i],g))
            return 'committed'
        except psycopg.errors.CheckViolation as e:
            if e.diag.message_primary != 'Learning group capacity exceeded':
                raise
            return 'capacity-rejected'
    with ThreadPoolExecutor(max_workers=2) as pool:
        results=list(pool.map(compete,range(2)))
    assert sorted(results)==['capacity-rejected','committed'], results
    with connect() as c:
        context(c)
        occupied=c.execute("SELECT (SELECT count(*) FROM student.enrollment WHERE tenant_id=%s AND group_id=%s AND status='ACTIVE')+(SELECT count(*) FROM admission.seat_reservation WHERE tenant_id=%s AND group_id=%s AND status='HELD' AND expires_at>now())",(t,g,t,g)).fetchone()[0]
        assert occupied==1, occupied

if __name__=='__main__':
    for kinds in [('enrollment','enrollment'),('reservation','reservation'),('enrollment','reservation')]:
        for _ in range(10):
            race(kinds)
        print(f'PASS: {kinds} 10 races; each one commit, one capacity rejection, occupancy one',flush=True)
