package com.etutor.institution;

import com.etutor.institution.StaffAccessService.Access;
import com.etutor.institution.StaffAccessService.BranchAccess;
import com.etutor.shared.validation.ValidIdempotencyKey;
import org.springframework.context.annotation.Profile;
import org.springframework.http.CacheControl;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RestController;

@RestController
@Profile("runtime-db")
public class StaffAccessController {
    public static final String PATH = "/v1/institution/staff-access";
    public static final String BRANCH_PATH = PATH + "/branch";

    private final StaffAccessService staffAccess;

    public StaffAccessController(StaffAccessService staffAccess) {
        this.staffAccess = staffAccess;
    }

    @GetMapping(PATH)
    public ResponseEntity<Access> read(Authentication authentication) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(staffAccess.read(authentication));
    }

    @PostMapping(path = BRANCH_PATH, consumes = "application/json")
    public BranchAccess changeBranch(Authentication authentication,
            @RequestHeader("Idempotency-Key") @ValidIdempotencyKey String key, @RequestBody BranchAccess command) {
        return staffAccess.changeBranch(authentication, key, command);
    }
}
