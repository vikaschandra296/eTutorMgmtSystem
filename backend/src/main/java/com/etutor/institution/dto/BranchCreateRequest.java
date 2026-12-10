package com.etutor.institution.dto;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
public record BranchCreateRequest(@NotBlank @Size(max=40) String code,
                                  @NotBlank @Size(max=200) String name) {}
