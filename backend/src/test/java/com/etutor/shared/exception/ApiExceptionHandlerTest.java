package com.etutor.shared.exception;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.web.bind.annotation.*;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

class ApiExceptionHandlerTest {
    @RestController
    static class ProbeController {
        @PostMapping("/probe")
        void create(@RequestHeader("Idempotency-Key") String key,
                    @Valid @RequestBody ProbeRequest request) {}
    }

    record ProbeRequest(@NotBlank String name) {}

    private final org.springframework.test.web.servlet.MockMvc mvc =
        MockMvcBuilders.standaloneSetup(new ProbeController())
            .setControllerAdvice(new ApiExceptionHandler()).build();

    @Test void rejectsInvalidDto() throws Exception {
        mvc.perform(post("/probe").header("Idempotency-Key", "key")
                .contentType(MediaType.APPLICATION_JSON).content("{\"name\":\" \"}"))
            .andExpect(status().isBadRequest())
            .andExpect(content().contentTypeCompatibleWith(MediaType.APPLICATION_PROBLEM_JSON))
            .andExpect(jsonPath("$.detail").value("Request validation failed."));
    }

    @Test void sanitizesMalformedJson() throws Exception {
        mvc.perform(post("/probe").header("Idempotency-Key", "key")
                .contentType(MediaType.APPLICATION_JSON).content("{secret"))
            .andExpect(status().isBadRequest())
            .andExpect(jsonPath("$.detail").value("Request validation failed."));
    }

    @Test void rejectsMissingHeader() throws Exception {
        mvc.perform(post("/probe").contentType(MediaType.APPLICATION_JSON)
                .content("{\"name\":\"Main\"}"))
            .andExpect(status().isBadRequest())
            .andExpect(jsonPath("$.detail").value("Request validation failed."));
    }
}
