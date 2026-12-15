package com.etutor.finance;

import com.etutor.onboarding.OnboardingWrites;
import java.math.BigDecimal;
import java.util.List;
import java.util.UUID;
import org.springframework.context.annotation.Profile;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.Authentication;
import org.springframework.stereotype.Service;

@Service
@Profile("runtime-db")
public class FeeReliefService {
    private final OnboardingWrites writes;
    private final JdbcTemplate jdbc;

    public FeeReliefService(OnboardingWrites writes, JdbcTemplate jdbc) {
        this.writes = writes;
        this.jdbc = jdbc;
    }

    public record Result(UUID requestId, String status) {}

    public Result request(Authentication auth, String key, UUID branch, UUID account, UUID demand,
            String category, String basis, BigDecimal value, String reason) {
        return writes.executeForBranch(auth, key, "finance.relief.request",
            List.of(branch, account, demand, category, basis, value, reason), Result.class, 202,
            (tenant, member) -> new Result(jdbc.queryForObject(
                "SELECT finance.request_fee_relief(?,?,?,?,?,?,?,?)", UUID.class,
                member, branch, account, demand, category, basis, value, reason), "PENDING"),
            Result::requestId, branch);
    }

    public Result decide(Authentication auth, String key, UUID branch, UUID account, UUID request, String decision) {
        return writes.executeForBranch(auth, key, "finance.relief.decide",
            List.of(branch, account, request, decision), Result.class, 200,
            (tenant, member) -> new Result(jdbc.queryForObject(
                "SELECT finance.decide_fee_relief(?,?,?,?,?)", UUID.class,
                member, branch, account, request, decision), decision), Result::requestId, branch);
    }
}
