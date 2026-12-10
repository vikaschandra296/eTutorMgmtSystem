package com.etutor.institution.dto;

import com.fasterxml.jackson.annotation.JsonCreator;
import com.fasterxml.jackson.annotation.JsonIgnore;
import com.fasterxml.jackson.databind.JsonNode;
import jakarta.validation.constraints.AssertTrue;
import jakarta.validation.constraints.NotBlank;

public record BranchCreateRequest(@NotBlank String code, @NotBlank String name) {
    @JsonCreator(mode = JsonCreator.Mode.DELEGATING)
    public static BranchCreateRequest fromJson(JsonNode body) {
        if (!body.isObject() || body.size() != 2 || !body.path("code").isTextual() || !body.path("name").isTextual()) {
            throw new IllegalArgumentException("Invalid branch request fields");
        }
        return new BranchCreateRequest(body.get("code").textValue(), body.get("name").textValue());
    }

    @JsonIgnore
    @AssertTrue(message = "Branch code or name is invalid")
    public boolean isTextValid() {
        return validText(code, 40) && validText(name, 200);
    }

    private static boolean validText(String value, int limit) {
        return value == null || (value.indexOf(0) < 0 && value.codePointCount(0, value.length()) <= limit);
    }
}
