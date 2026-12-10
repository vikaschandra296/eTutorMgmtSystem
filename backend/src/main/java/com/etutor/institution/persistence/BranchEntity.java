package com.etutor.institution.persistence;

import com.etutor.institution.domain.Branch;
import jakarta.persistence.*;

@Entity
@Table(schema = "institution", name = "branch")
public class BranchEntity {
    @EmbeddedId
    private BranchId key;
    @Column(nullable = false, columnDefinition = "text")
    private String code;
    @Column(nullable = false, columnDefinition = "text")
    private String name;
    @Enumerated(EnumType.STRING)
    @Column(nullable = false, columnDefinition = "text")
    private Branch.Status status;
    @Column(nullable = false)
    private long version;

    protected BranchEntity() {}
    public BranchEntity(Branch branch) {
        key = new BranchId(branch.tenantId(), branch.id());
        code = branch.code();
        name = branch.name();
        status = branch.status();
        version = branch.version();
    }
    public Branch toDomain() {
        return new Branch(key.tenantId(), key.id(), code, name, status, version);
    }
}
