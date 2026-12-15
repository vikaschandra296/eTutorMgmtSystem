package com.etutor.academic;


import com.fasterxml.jackson.databind.JsonNode;
import java.util.UUID;
import org.springframework.context.annotation.Profile;
import org.springframework.http.CacheControl;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.server.ResponseStatusException;

@RestController
@Profile("runtime-db")
@RequestMapping("/v1/academic/teacher-workspace")
public class TeacherWorkspaceController {
    private final TeacherWorkspaceService teacherWorkspace;

    public TeacherWorkspaceController(TeacherWorkspaceService teacherWorkspace) {
        this.teacherWorkspace = teacherWorkspace;
    }

    @PostMapping
    public ResponseEntity<JsonNode> workspace(Authentication auth, @RequestBody JsonNode body) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(teacherWorkspace.plan(auth, id(body, "branchId")));
    }

    private static String field(JsonNode body, String key, int max) {
        String value = body.path(key).textValue();
        if (value == null || value.length() > max || value.chars().anyMatch(Character::isISOControl)) throw invalid();
        if (!value.equals(value.strip())) throw invalid();
        return value;
    }

    private static UUID id(JsonNode body, String key) {
        String value = field(body, key, 36);
        try {
            UUID result = UUID.fromString(value);
            if (result.toString().equalsIgnoreCase(value)) return result;
        } catch (IllegalArgumentException malformed) {
            throw invalid();
        }
        throw invalid();
    }

    private static ResponseStatusException invalid() {
        return new ResponseStatusException(HttpStatus.BAD_REQUEST, "Check the branch ID and try again.");
    }

}
