package com.etutor.institution.dto;
import java.util.UUID;
public record BranchResponse(UUID id, String code, String name, String status, long version) {}
