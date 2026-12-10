package com.etutor.institution.dto;
import com.fasterxml.jackson.annotation.JsonAnySetter;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
public record BranchCreateRequest(@NotBlank @Size(max=40) String code,
                                  @NotBlank @Size(max=200) String name) {
    @JsonAnySetter
    public void rejectUnknownField(String name, Object value) {
        throw new IllegalArgumentException("Unknown branch request field");
    }
}
