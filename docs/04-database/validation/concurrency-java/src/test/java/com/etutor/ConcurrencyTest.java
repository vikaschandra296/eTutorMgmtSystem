package com.etutor;

import org.junit.jupiter.api.Test;
import java.sql.*;
import java.util.UUID;
import java.util.concurrent.*;
import static org.junit.jupiter.api.Assertions.*;

class ConcurrencyTest {
    Connection connect() throws SQLException {
        return DriverManager.getConnection("jdbc:postgresql://" + System.getenv("PGHOST") + ":" +
            System.getenv("PGPORT") + "/" + System.getenv("PGDATABASE"),
            System.getenv("PGUSER"), System.getenv("PGPASSWORD"));
    }
    void setTenant(Connection connection, UUID tenant) throws SQLException {
        try (var statement=connection.prepareStatement("SELECT set_config('app.tenant_id', ?, false)")) {
            statement.setString(1,tenant.toString());
            statement.execute();
        }
    }
    @Test void consumerInboxClaims() throws Exception {
        UUID t=UUID.randomUUID();
        String role="inbox_race_"+UUID.randomUUID().toString().replace("-","");
        try(var c=connect();var q=c.createStatement()) {
            q.execute("INSERT INTO platform.tenant(id,slug,display_name,status) VALUES('"+t+"','race-"+t+"','Race fixture','ACTIVE')");
            q.execute("CREATE ROLE "+role+" NOLOGIN NOSUPERUSER NOBYPASSRLS");
            try {
                q.execute("GRANT USAGE ON SCHEMA integration TO "+role);
                q.execute("GRANT SELECT,INSERT ON integration.consumer_inbox TO "+role);
                for(int i=0;i<2;i++) {
                    UUID e=UUID.randomUUID();
                    String claim="INSERT INTO integration.consumer_inbox(tenant_id,consumer_name,event_id,event_hash) VALUES('"+t+"','billing','"+e+"',decode(repeat('ab',32),'hex'))";
                    compete(t,874+i*2,claim,claim,i==0?"23505":"00000",
                        "SELECT count(*) FROM integration.consumer_inbox WHERE tenant_id='"+t+"' AND consumer_name='billing' AND event_id='"+e+"'",i==1,Connection.TRANSACTION_READ_COMMITTED,role);
                }
            } finally {
                q.execute("DROP OWNED BY "+role);
                q.execute("DROP ROLE "+role);
            }
        }
    }
    @Test void idempotencyClaims() throws Exception {
        UUID t=UUID.randomUUID(), a=UUID.randomUUID();
        String role="idem_race_"+UUID.randomUUID().toString().replace("-","");
        try(var c=connect();var q=c.createStatement()) {
            q.execute("INSERT INTO platform.tenant(id,slug,display_name,status) VALUES('"+t+"','race-"+t+"','Race fixture','ACTIVE')");
            q.execute("INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES('"+t+"','"+a+"','test','actor','ACTIVE')");
            q.execute("CREATE ROLE "+role+" NOLOGIN NOSUPERUSER NOBYPASSRLS");
            try {
                q.execute("GRANT USAGE ON SCHEMA integration TO "+role);
                q.execute("GRANT SELECT,INSERT ON integration.idempotency_request TO "+role);
                for(int i=0;i<2;i++) {
                    String key="K"+i;
                    String claim="INSERT INTO integration.idempotency_request(tenant_id,actor_id,operation,idempotency_key,request_hash) VALUES('"+t+"','"+a+"','PAY','"+key+"',decode(repeat('ab',32),'hex'))";
                    compete(t,850+i*2,claim,claim,i==0?"23505":"00000",
                        "SELECT count(*) FROM integration.idempotency_request WHERE tenant_id='"+t+"' AND idempotency_key='"+key+"'",i==1,Connection.TRANSACTION_READ_COMMITTED,role);
                }
            } finally {
                q.execute("DROP OWNED BY "+role);
                q.execute("DROP ROLE "+role);
            }
        }
    }
    @Test void duplicateBranch() throws Exception {
        UUID tenant = UUID.randomUUID();
        try (var c = connect()) {
            c.createStatement().execute("INSERT INTO platform.tenant(id,slug,display_name,status) VALUES('" + tenant + "','race-" + tenant + "','Race fixture','ACTIVE')");
        }
        compete(744, "INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES('" + tenant + "',gen_random_uuid(),'RACE','Race','ACTIVE')",
            "23505", "SELECT count(*) FROM institution.branch WHERE tenant_id='" + tenant + "' AND code='RACE'");
    }
    @Test void duplicateLibraryLoan() throws Exception {
        UUID t=UUID.randomUUID(), b=UUID.randomUUID(), s=UUID.randomUUID(), lc=UUID.randomUUID(), lt=UUID.randomUUID(), cp=UUID.randomUUID(), lp=UUID.randomUUID(), lm=UUID.randomUUID();
        try(var c=connect(); var q=c.createStatement()) {
            q.execute("INSERT INTO platform.tenant(id,slug,display_name,status) VALUES('"+t+"','race-"+t+"','Race fixture','ACTIVE')");
            q.execute("INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES('"+t+"','"+b+"','MAIN','Main','ACTIVE')");
            q.execute("INSERT INTO student.person(tenant_id,id,student_no,legal_name) VALUES('"+t+"','"+s+"','S1','Synthetic')");
            q.execute("INSERT INTO library.category VALUES('"+t+"','"+lc+"','BOOK','Books')");
            q.execute("INSERT INTO library.title(tenant_id,id,category_id,title) VALUES('"+t+"','"+lt+"','"+lc+"','Book')");
            q.execute("INSERT INTO library.copy VALUES('"+t+"','"+cp+"','"+b+"','"+lt+"','C1','GOOD')");
            q.execute("INSERT INTO library.policy VALUES('"+t+"','"+lp+"','"+b+"','STD',3,14,1,1,'INR')");
            q.execute("INSERT INTO library.member VALUES('"+t+"','"+lm+"','"+b+"','"+lp+"','"+s+"',NULL,'ACTIVE')");
        }
        compete(746, "INSERT INTO library.loan(tenant_id,id,branch_id,copy_id,member_id,issued_at,due_at,status) VALUES('"+t+"',gen_random_uuid(),'"+b+"','"+cp+"','"+lm+"',now(),now()+interval '14 days','OPEN')",
            "23505", "SELECT count(*) FROM library.loan WHERE tenant_id='"+t+"' AND copy_id='"+cp+"' AND status='OPEN'");
    }
    @Test void overlappingHostelAllocation() throws Exception {
        UUID t=UUID.randomUUID(), b=UUID.randomUUID(), y=UUID.randomUUID(), p=UUID.randomUUID(), g=UUID.randomUUID(), s=UUID.randomUUID(), n=UUID.randomUUID(), h=UUID.randomUUID(), rm=UUID.randomUUID(), bd=UUID.randomUUID();
        try(var c=connect(); var q=c.createStatement()) {
            setTenant(c,t);
            q.execute("INSERT INTO platform.tenant(id,slug,display_name,status) VALUES('"+t+"','race-"+t+"','Race fixture','ACTIVE')");
            q.execute("INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES('"+t+"','"+b+"','MAIN','Main','ACTIVE')");
            q.execute("INSERT INTO academic.academic_year(tenant_id,id,code,starts_on,ends_on,status) VALUES('"+t+"','"+y+"','2027','2027-04-01','2028-03-31','ACTIVE')");
            q.execute("INSERT INTO academic.program(tenant_id,id,code,name,kind) VALUES('"+t+"','"+p+"','SCHOOL','School','SCHOOL')");
            q.execute("INSERT INTO academic.learning_group(tenant_id,id,branch_id,year_id,program_id,code,capacity) VALUES('"+t+"','"+g+"','"+b+"','"+y+"','"+p+"','G1',40)");
            q.execute("INSERT INTO student.person(tenant_id,id,student_no,legal_name) VALUES('"+t+"','"+s+"','S1','Synthetic')");
            q.execute("INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,starts_on,status) VALUES('"+t+"','"+n+"','"+s+"','"+g+"','2027-04-01','ACTIVE')");
            q.execute("INSERT INTO hostel.residence VALUES('"+t+"','"+h+"','"+b+"','H1','Hostel','ACTIVE')");
            q.execute("INSERT INTO hostel.room VALUES('"+t+"','"+rm+"','"+h+"','R1','ACTIVE')");
            q.execute("INSERT INTO hostel.bed VALUES('"+t+"','"+bd+"','"+rm+"','"+h+"','B1','ACTIVE')");
        }
        compete(748, "INSERT INTO hostel.allocation VALUES('"+t+"',gen_random_uuid(),'"+h+"','"+bd+"','"+n+"','2027-04-01',NULL,'ACTIVE')",
            "23P01", "SELECT count(*) FROM hostel.allocation WHERE tenant_id='"+t+"' AND bed_id='"+bd+"'");
    }
    @Test void timetableConflicts() throws Exception {
        for (int conflict=0; conflict<3; conflict++) {
            UUID t=UUID.randomUUID(), b=UUID.randomUUID(), y=UUID.randomUUID(), p=UUID.randomUUID(), sub=UUID.randomUUID();
            UUID[] g={UUID.randomUUID(),UUID.randomUUID()}, e={UUID.randomUUID(),UUID.randomUUID()}, room={UUID.randomUUID(),UUID.randomUUID()};
            try(var c=connect(); var q=c.createStatement()) {
                q.execute("INSERT INTO platform.tenant(id,slug,display_name,status) VALUES('"+t+"','race-"+t+"','Race fixture','ACTIVE')");
                q.execute("INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES('"+t+"','"+b+"','MAIN','Main','ACTIVE')");
                q.execute("INSERT INTO academic.academic_year(tenant_id,id,code,starts_on,ends_on,status) VALUES('"+t+"','"+y+"','2027','2027-04-01','2028-03-31','ACTIVE')");
                q.execute("INSERT INTO academic.program(tenant_id,id,code,name,kind) VALUES('"+t+"','"+p+"','SCHOOL','School','SCHOOL')");
                q.execute("INSERT INTO academic.subject(tenant_id,id,code,name) VALUES('"+t+"','"+sub+"','MATH','Math')");
                for(int i=0;i<2;i++) {
                    q.execute("INSERT INTO academic.learning_group(tenant_id,id,branch_id,year_id,program_id,code,capacity) VALUES('"+t+"','"+g[i]+"','"+b+"','"+y+"','"+p+"','G"+i+"',40)");
                    q.execute("INSERT INTO academic.group_subject VALUES('"+t+"','"+g[i]+"','"+sub+"',5)");
                    q.execute("INSERT INTO hr.employee(tenant_id,id,employee_no,legal_name,status) VALUES('"+t+"','"+e[i]+"','E"+i+"','Synthetic','ACTIVE')");
                    q.execute("INSERT INTO institution.facility(tenant_id,id,branch_id,code,name,capacity) VALUES('"+t+"','"+room[i]+"','"+b+"','R"+i+"','Room',40)");
                }
            }
            String prefix="INSERT INTO academic.timetable_slot(tenant_id,id,group_id,subject_id,teacher_id,facility_id,starts_at,ends_at,status) VALUES('"+t+"',gen_random_uuid(),";
            String first=prefix+"'"+g[0]+"','"+sub+"','"+e[0]+"','"+room[0]+"','2027-04-02 09:00+00','2027-04-02 10:00+00','SCHEDULED')";
            String second=prefix+"'"+g[conflict==0?0:1]+"','"+sub+"','"+e[conflict==1?0:1]+"','"+room[conflict==2?0:1]+"','2027-04-02 09:30+00','2027-04-02 10:30+00','SCHEDULED')";
            compete(750+2*conflict, first, second, "23P01", "SELECT count(*) FROM academic.timetable_slot WHERE tenant_id='"+t+"'");
        }
    }
    @Test void journalPostingRaces() throws Exception {
        for(int scenario=0;scenario<2;scenario++) {
            UUID t=UUID.randomUUID(), m=UUID.randomUUID(), q=UUID.randomUUID(), a=UUID.randomUUID(), b=UUID.randomUUID(), j=UUID.randomUUID();
            try(var c=connect();var st=c.createStatement()) {
                st.execute("INSERT INTO platform.tenant(id,slug,display_name,status) VALUES('"+t+"','race-"+t+"','Race fixture','ACTIVE')");
                st.execute("INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES('"+t+"','"+m+"','test','maker','ACTIVE'),('"+t+"','"+q+"','test','checker','ACTIVE')");
                st.execute("INSERT INTO finance.ledger_account VALUES('"+t+"','"+a+"','CASH','Cash','ASSET','INR'),('"+t+"','"+b+"','REV','Revenue','REVENUE','INR')");
                st.execute("INSERT INTO finance.journal(tenant_id,id,currency,reference,effective_on,created_by) VALUES('"+t+"','"+j+"','INR','J1',current_date,'"+m+"')");
                st.execute("INSERT INTO finance.journal_line VALUES('"+t+"','"+j+"',1,'"+a+"','INR',100,0),('"+t+"','"+j+"',2,'"+b+"','INR',0,100)");
            }
            String post="UPDATE finance.journal SET status='POSTED',posted_by='"+q+"',posted_at=now() WHERE tenant_id='"+t+"' AND id='"+j+"'";
            String edit="UPDATE finance.journal_line SET debit=200 WHERE tenant_id='"+t+"' AND journal_id='"+j+"' AND line_no=1";
            compete(756+scenario*2,post,scenario==0?post:edit,"23514",
                "SELECT count(*) FROM finance.journal WHERE tenant_id='"+t+"' AND id='"+j+"' AND status='POSTED' AND (SELECT count(*) FROM finance.journal_line WHERE tenant_id='"+t+"' AND journal_id='"+j+"')=2 AND (SELECT sum(debit-credit) FROM finance.journal_line WHERE tenant_id='"+t+"' AND journal_id='"+j+"')=0");
        }
    }
    @Test void duplicateReconciliation() throws Exception {
        UUID t=UUID.randomUUID();
        try(var c=connect();var st=c.createStatement()) {
            st.execute("INSERT INTO platform.tenant(id,slug,display_name,status) VALUES('"+t+"','race-"+t+"','Race fixture','ACTIVE')");
        }
        compete(760,"INSERT INTO finance.reconciliation_item(tenant_id,id,provider,provider_account,external_reference,currency,amount,received_at) VALUES('"+t+"',gen_random_uuid(),'TEST','ACCOUNT','REF','INR',100,now())","23505",
            "SELECT count(*) FROM finance.reconciliation_item WHERE tenant_id='"+t+"' AND external_reference='REF'");
    }
    @Test void financialAllocationRaces() throws Exception {
        for(int scenario=0;scenario<12;scenario++) {
            UUID t=UUID.randomUUID(), b=UUID.randomUUID(), y=UUID.randomUUID(), p=UUID.randomUUID(), g=UUID.randomUUID(), st=UUID.randomUUID(), n=UUID.randomUUID(), a=UUID.randomUUID(), h=UUID.randomUUID(), fs=UUID.randomUUID(), m=UUID.randomUUID();
            UUID[] installment={UUID.randomUUID(),UUID.randomUUID()}, demand={UUID.randomUUID(),UUID.randomUUID()}, pay={UUID.randomUUID(),UUID.randomUUID()};
            try(var c=connect();var q=c.createStatement()) {
                setTenant(c,t);
                q.execute("INSERT INTO platform.tenant(id,slug,display_name,status) VALUES('"+t+"','race-"+t+"','Race fixture','ACTIVE')");
                q.execute("INSERT INTO institution.branch(tenant_id,id,code,name,status) VALUES('"+t+"','"+b+"','MAIN','Main','ACTIVE')");
                q.execute("INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES('"+t+"','"+m+"','test','maker','ACTIVE')");
                q.execute("INSERT INTO academic.academic_year(tenant_id,id,code,starts_on,ends_on,status) VALUES('"+t+"','"+y+"','2027','2027-04-01','2028-03-31','ACTIVE')");
                q.execute("INSERT INTO academic.program(tenant_id,id,code,name,kind) VALUES('"+t+"','"+p+"','SCHOOL','School','SCHOOL')");
                q.execute("INSERT INTO academic.learning_group(tenant_id,id,branch_id,year_id,program_id,code,capacity) VALUES('"+t+"','"+g+"','"+b+"','"+y+"','"+p+"','G1',40)");
                q.execute("INSERT INTO student.person(tenant_id,id,student_no,legal_name) VALUES('"+t+"','"+st+"','S1','Synthetic')");
                q.execute("INSERT INTO student.enrollment(tenant_id,id,student_id,group_id,starts_on,status) VALUES('"+t+"','"+n+"','"+st+"','"+g+"','2027-04-01','ACTIVE')");
                q.execute("INSERT INTO finance.fee_account VALUES('"+t+"','"+a+"','"+n+"','INR')");
                q.execute("INSERT INTO finance.fee_head VALUES('"+t+"','"+h+"','TUITION','Tuition','REVENUE')");
                q.execute("INSERT INTO finance.fee_structure VALUES('"+t+"','"+fs+"','"+g+"',1,'INR','PUBLISHED')");
                for(int i=0;i<2;i++) {
                    q.execute("INSERT INTO finance.installment VALUES('"+t+"','"+installment[i]+"','"+fs+"','"+h+"','2027-05-01',100)");
                    q.execute("INSERT INTO finance.demand VALUES('"+t+"','"+demand[i]+"','"+a+"','"+installment[i]+"',100,'2027-05-01')");
                    q.execute("INSERT INTO finance.payment(tenant_id,id,account_id,currency,amount,idempotency_key,provider,provider_account,status) VALUES('"+t+"','"+pay[i]+"','"+a+"','INR',100,'P"+i+"','TEST','A','SETTLED')");
                }
                if(scenario==4 || scenario==5) {
                    UUID provider=UUID.randomUUID(), scheme=UUID.randomUUID(), budget=UUID.randomUUID(), application=UUID.randomUUID(), award=UUID.randomUUID(), checker=UUID.randomUUID();
                    q.execute("INSERT INTO iam.membership(tenant_id,id,issuer,subject,status) VALUES('"+t+"','"+checker+"','test','checker','ACTIVE')");
                    q.execute("INSERT INTO finance.scholarship_provider VALUES('"+t+"','"+provider+"','GOV','Government','GOVERNMENT')");
                    q.execute("INSERT INTO finance.scholarship_scheme VALUES('"+t+"','"+scheme+"','"+provider+"','MERIT',1,'Merit','{}','ACTIVE')");
                    q.execute("INSERT INTO finance.scholarship_budget VALUES('"+t+"','"+budget+"','"+scheme+"','"+y+"','INR',1000)");
                    q.execute("INSERT INTO finance.scholarship_application(tenant_id,id,scheme_id,enrollment_id,requested_by,status,reviewed_by) VALUES('"+t+"','"+application+"','"+scheme+"','"+n+"','"+m+"','APPROVED','"+checker+"')");
                    q.execute("INSERT INTO finance.scholarship_award VALUES('"+t+"','"+award+"','"+application+"','"+scheme+"','"+n+"','"+budget+"','INR',100,'ACTIVE')");
                    q.execute("INSERT INTO finance.scholarship_disbursement(tenant_id,id,award_id,enrollment_id,currency,amount,idempotency_key,method,status,settled_at) VALUES('"+t+"','"+pay[1]+"','"+award+"','"+n+"','INR',100,'D1','FEE_CREDIT','SETTLED',now())");
                }
            }
            String first="INSERT INTO finance.allocation VALUES('"+t+"','"+pay[0]+"','"+demand[0]+"','"+a+"',60)";
            String second=switch(scenario) {
                case 0 -> "INSERT INTO finance.allocation VALUES('"+t+"','"+pay[0]+"','"+demand[1]+"','"+a+"',60)";
                case 1 -> "INSERT INTO finance.allocation VALUES('"+t+"','"+pay[1]+"','"+demand[0]+"','"+a+"',60)";
                default -> "INSERT INTO finance.refund_request(tenant_id,id,payment_id,amount,requested_by,status) VALUES('"+t+"',gen_random_uuid(),'"+pay[0]+"',60,'"+m+"','REQUESTED')";
            };
            if(scenario==11) {
                String role="finance_race_"+UUID.randomUUID().toString().replace("-","");
                try(var admin=connect();var q=admin.createStatement()) {
                    q.execute("CREATE ROLE "+role+" NOLOGIN NOSUPERUSER NOBYPASSRLS");
                    try {
                        q.execute("GRANT USAGE ON SCHEMA finance TO "+role);
                        q.execute("GRANT INSERT ON finance.allocation TO "+role);
                        String competing="INSERT INTO finance.allocation VALUES('"+t+"','"+pay[0]+"','"+demand[1]+"','"+a+"',60)";
                        compete(t,824,first,competing,"23514",
                            "SELECT count(*) FROM finance.allocation WHERE tenant_id='"+t+"' AND demand_id='"+demand[0]+"' AND amount=60 AND (SELECT count(*) FROM finance.allocation WHERE tenant_id='"+t+"')=1",
                            false,Connection.TRANSACTION_READ_COMMITTED,role);
                    } finally {
                        q.execute("DROP OWNED BY "+role);
                        q.execute("DROP ROLE "+role);
                    }
                }
                continue;
            }
            if(scenario>=9) {
                String competing="INSERT INTO finance.allocation VALUES('"+t+"','"+pay[0]+"','"+demand[1]+"','"+a+"',60)";
                compete(t,802+(scenario-9)*2,first,competing,"40001",
                    "SELECT count(*) FROM finance.allocation WHERE tenant_id='"+t+"' AND demand_id='"+demand[0]+"' AND amount=60 AND (SELECT count(*) FROM finance.allocation WHERE tenant_id='"+t+"')=1",
                    false,scenario==9?java.sql.Connection.TRANSACTION_REPEATABLE_READ:java.sql.Connection.TRANSACTION_SERIALIZABLE);
                continue;
            }
            if(scenario>=6) {
                String reduction="UPDATE finance.payment SET amount=50 WHERE tenant_id='"+t+"' AND id='"+pay[0]+"'";
                String allocationCount="SELECT count(*) FROM finance.allocation WHERE tenant_id='"+t+"' AND amount=60";
                if(scenario==6) {
                    compete(t,796,first,reduction,"23514",allocationCount+" AND EXISTS(SELECT 1 FROM finance.payment WHERE tenant_id='"+t+"' AND id='"+pay[0]+"' AND amount=100)");
                } else if(scenario==7) {
                    compete(t,798,reduction,first,"23514","SELECT count(*) FROM finance.payment WHERE tenant_id='"+t+"' AND id='"+pay[0]+"' AND amount=50 AND NOT EXISTS(SELECT 1 FROM finance.allocation WHERE tenant_id='"+t+"')");
                } else {
                    String competing="INSERT INTO finance.allocation VALUES('"+t+"','"+pay[0]+"','"+demand[1]+"','"+a+"',60)";
                    compete(t,800,first,competing,"00000",allocationCount+" AND demand_id='"+demand[1]+"' AND NOT EXISTS(SELECT 1 FROM finance.allocation WHERE tenant_id='"+t+"' AND demand_id='"+demand[0]+"')",true);
                }
                continue;
            }
            if(scenario>=3) {
                String allocation=first;
                String rival=scenario==3?second:"INSERT INTO finance.scholarship_fee_credit(tenant_id,disbursement_id,enrollment_id,currency,account_id,demand_id,amount) VALUES('"+t+"','"+pay[1]+"','"+n+"','INR','"+a+"','"+demand[0]+"',60)";
                boolean reverse=scenario!=4;
                String winner=reverse?(scenario==3?"finance.refund_request":"finance.scholarship_fee_credit"):"finance.allocation";
                String loser=reverse?"finance.allocation":"finance.scholarship_fee_credit";
                compete(t,784+scenario*2,reverse?rival:allocation,reverse?allocation:rival,"23514",
                    "SELECT count(*) FROM "+winner+" WHERE tenant_id='"+t+"' AND amount=60 AND NOT EXISTS(SELECT 1 FROM "+loser+" WHERE tenant_id='"+t+"')");
                continue;
            }
            compete(t,784+scenario*2,first,second,"23514",
                "SELECT count(*) FROM finance.allocation WHERE tenant_id='"+t+"' AND payment_id='"+pay[0]+"' AND demand_id='"+demand[0]+"' AND amount=60 AND (SELECT count(*) FROM finance.allocation WHERE tenant_id='"+t+"')=1 AND NOT EXISTS(SELECT 1 FROM finance.refund_request WHERE tenant_id='"+t+"')");
        }
    }
    void compete(int id, String insert, String expected, String countSql) throws Exception {
        compete(id, insert, insert, expected, countSql);
    }
    void compete(int id, String insert, String competingInsert, String expected, String countSql) throws Exception {
        compete(id,insert,competingInsert,expected,countSql,false);
    }
    void compete(int id, String insert, String competingInsert, String expected, String countSql, boolean rollbackWinner) throws Exception {
        compete(id,insert,competingInsert,expected,countSql,rollbackWinner,java.sql.Connection.TRANSACTION_READ_COMMITTED);
    }
    void compete(int id, String insert, String competingInsert, String expected, String countSql, boolean rollbackWinner, int isolation) throws Exception {
        compete(null,id,insert,competingInsert,expected,countSql,rollbackWinner,isolation);
    }
    void compete(UUID tenant,int id,String insert,String competingInsert,String expected,String countSql) throws Exception {
        compete(tenant,id,insert,competingInsert,expected,countSql,false);
    }
    void compete(UUID tenant,int id,String insert,String competingInsert,String expected,String countSql,boolean rollbackWinner) throws Exception {
        compete(tenant,id,insert,competingInsert,expected,countSql,rollbackWinner,Connection.TRANSACTION_READ_COMMITTED);
    }
    void compete(UUID tenant,int id,String insert,String competingInsert,String expected,String countSql,boolean rollbackWinner,int isolation) throws Exception {
        compete(tenant,id,insert,competingInsert,expected,countSql,rollbackWinner,isolation,null);
    }
    void compete(UUID tenant,int id,String insert,String competingInsert,String expected,String countSql,boolean rollbackWinner,int isolation,String role) throws Exception {
        try (var observer = connect(); var first = connect(); var second = connect();
             var executor = Executors.newVirtualThreadPerTaskExecutor()) {
            if(tenant!=null) {
                setTenant(observer,tenant);
                setTenant(first,tenant);
                setTenant(second,tenant);
            }
            if(role!=null) {
                first.createStatement().execute("SET ROLE "+role);
                second.createStatement().execute("SET ROLE "+role);
            }
            second.setTransactionIsolation(isolation);
            first.setAutoCommit(false);
            first.createStatement().executeUpdate(insert);
            String tag = "race-" + UUID.randomUUID();
            second.createStatement().execute("SET application_name='" + tag + "'");
            second.createStatement().execute("SET statement_timeout='15s'");
            Future<String> result = executor.submit(() -> {
                try { second.createStatement().executeUpdate(competingInsert); return "00000"; }
                catch (SQLException e) { return e.getSQLState(); }
            });
            try {
                boolean blocked = false;
                long deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(8);
                while (System.nanoTime() < deadline && !result.isDone()) {
                    try (var rows = observer.createStatement().executeQuery("SELECT count(*) FROM pg_stat_activity WHERE application_name='" + tag + "' AND wait_event_type='Lock'")) {
                        rows.next();
                        if (rows.getInt(1) == 1) { blocked = true; break; }
                    }
                    Thread.sleep(100);
                }
                assertTrue(blocked, "Competitor must wait on a database lock");
                if(rollbackWinner) first.rollback(); else first.commit();
                assertEquals(expected, result.get(20, TimeUnit.SECONDS));
                System.out.println("PASS: DB-T" + id);
                try (var rows = observer.createStatement().executeQuery(countSql)) {
                    rows.next();
                    assertEquals(1, rows.getInt(1));
                }
                System.out.println("PASS: DB-T" + (id+1));
            } finally {
                first.rollback();
            }
        }
    }
}
