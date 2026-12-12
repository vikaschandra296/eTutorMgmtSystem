package com.etutor.institution;

import com.etutor.onboarding.OnboardingWrites;
import com.etutor.shared.validation.ValidIdempotencyKey;
import com.etutor.shared.persistence.TenantTransactionRunner;
import com.etutor.shared.security.AuthenticatedActorResolver;
import java.util.List;
import java.util.UUID;
import org.springframework.context.annotation.Profile;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.Authentication;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

@RestController
@Profile("runtime-db")
public class StaffAccessController {
    public static final String PATH = "/v1/institution/staff-access";

    public static final String BRANCH_PATH = PATH + "/branch";
    private final OnboardingWrites writes;
    private final AuthenticatedActorResolver actors;
    private final TenantTransactionRunner transactions;
    private final JdbcTemplate jdbc;

    public StaffAccessController(AuthenticatedActorResolver actors, TenantTransactionRunner transactions,
            JdbcTemplate jdbc, OnboardingWrites writes) {
        this.writes = writes;
        this.actors = actors;
        this.transactions = transactions;
        this.jdbc = jdbc;
    }

    @GetMapping(PATH)
    public ResponseEntity<Access> read(Authentication authentication) {
        var actor = actors.resolve(authentication);
        var tenant = actors.tenantId(authentication);
        Object username = ((JwtAuthenticationToken) authentication).getToken().getClaims().get("preferred_username");
        String displayName = username instanceof String value && !value.isBlank() ? value : null;
        var access = transactions.executeAuthorizedRead(tenant, () -> {
            UUID membership = jdbc.query("""
                SELECT id FROM iam.membership
                WHERE tenant_id = ? AND issuer = ? AND subject = ? AND status = 'ACTIVE'
                  AND platform.active_runtime_tenant()
                """, rows -> rows.next() ? rows.getObject(1, UUID.class) : null,
                tenant, actor.issuer(), actor.subject());
            if (membership == null) {
                throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Active school membership required.");
            }
            var permissions = jdbc.queryForList("""
                SELECT DISTINCT rp.permission_code
                FROM iam.membership_role mr JOIN iam.role_permission rp
                  ON (rp.tenant_id, rp.role_id) = (mr.tenant_id, mr.role_id)
                WHERE mr.tenant_id = ? AND mr.membership_id = ?
                ORDER BY rp.permission_code
                """, String.class, tenant, membership);
            var branches = jdbc.query("""
                SELECT b.id, b.code, b.name, b.status
                FROM iam.branch_grant g JOIN institution.branch b
                  ON (b.tenant_id, b.id) = (g.tenant_id, g.branch_id)
                WHERE g.tenant_id = ? AND g.membership_id = ?
                ORDER BY b.name, b.id
                """, (row, index) -> new Branch(row.getObject("id", UUID.class), row.getString("code"),
                    row.getString("name"), row.getString("status")), tenant, membership);
            return new Access(tenant, membership, displayName, permissions, branches);
        });
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(access);
    }

    @PostMapping(path = BRANCH_PATH, consumes = "application/json")
    public BranchAccess changeBranch(Authentication authentication,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key, @RequestBody BranchAccess command) {
        if (command.membershipId() == null || command.branchId() == null || command.enabled() == null) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Member, branch and access decision are required.");
        }
        return writes.executeForBranch(authentication, key, "iam.branch.manage",
            List.of(command.membershipId(), command.branchId(), command.enabled()), BranchAccess.class, 200,
            (tenant, actor) -> new BranchAccess(command.membershipId(), command.branchId(), jdbc.queryForObject(
                "SELECT iam.set_staff_branch_access(?,?,?,?)", Boolean.class,
                actor, command.membershipId(), command.branchId(), command.enabled())),
            BranchAccess::membershipId, command.branchId());
    }

    public record BranchAccess(UUID membershipId, UUID branchId, Boolean enabled) {}

    public record Access(UUID tenantId, UUID membershipId, String displayName, List<String> permissions, List<Branch> branches) {}
    public record Branch(UUID id, String code, String name, String status) {}
}
