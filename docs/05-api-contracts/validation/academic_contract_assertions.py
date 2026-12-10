"""Fail-closed structural regression for the academic API contract (not a provider test)."""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
spec = json.loads((ROOT / "academic-configuration.openapi.yaml").read_text())
paths = spec["paths"]
expected = {
    "/v1/academic/academic-years": "post",
    "/v1/academic/programs": "post",
    "/v1/academic/learning-groups": "post",
    "/v1/academic/learning-groups/{groupId}/capacity": "patch",
}
assert set(paths) == set(expected), "Unexpected academic operations"
assert spec["security"] == [{"bearerAuth": []}], "Authentication must be required globally"
problem = spec["components"]["schemas"]["Problem"]
assert {"type", "title", "status"} <= set(problem["required"])
assert problem["type"] == "object"
key = spec["components"]["parameters"]["IdempotencyKey"]
assert key["required"] and key["in"] == "header"
assert key["schema"]["maxLength"] == 128 and key["schema"]["minLength"] == 1
assert key["schema"]["pattern"], "Keys must reject whitespace-only values"
for path, method in expected.items():
    assert "tenantId" not in path, "Tenant identity must come from verified membership"
    operation = paths[path][method]
    assert {"$ref": "#/components/parameters/IdempotencyKey"} in operation["parameters"]
    request = operation["requestBody"]["content"]["application/json"]["schema"]
    if "$ref" in request:
        name = request["$ref"].split("/")[-1]
        request = spec["components"]["schemas"][name]
    assert request["additionalProperties"] is False, f"{path} accepts unrecognized properties"
    assert "tenantId" not in request["properties"], f"{path} permits client-selected tenant"
    for status in ("400", "401", "403", "404", "409"):
        response = operation["responses"][status]
        assert response["content"]["application/problem+json"]["schema"] == {
            "$ref": "#/components/schemas/Problem"
        }, f"{path} {status} must use RFC 9457"
    assert operation["responses"]["201" if method == "post" else "200"]
patch = paths["/v1/academic/learning-groups/{groupId}/capacity"]["patch"]
request = patch["requestBody"]["content"]["application/json"]["schema"]
assert {"capacity", "expectedCapacity", "expectedRevision"} <= set(request["required"])
assert request["properties"]["expectedRevision"]["minimum"] == 0
result = patch["responses"]["200"]["content"]["application/json"]["schema"]
assert result == {"$ref": "#/components/schemas/GroupCapacity"}
read = paths["/v1/academic/learning-groups/{groupId}/capacity"]["get"]
assert read.get("security", spec["security"]) == [{"bearerAuth": []}]
assert read["parameters"] == [patch["parameters"][0]]
assert "requestBody" not in read
assert read["responses"]["200"]["content"]["application/json"]["schema"] == result
for operation in (read, patch):
    cache_control = operation["responses"]["200"]["headers"]["Cache-Control"]
    assert cache_control["required"] and cache_control["schema"]["enum"] == ["no-store"]
assert set(spec["components"]["schemas"]["GroupCapacity"]["required"]) == {"id", "capacity", "revision"}
for status in ("400", "401", "403", "404"):
    assert read["responses"][status] == patch["responses"][status]
print("PASS: academic write contracts and authenticated capacity read with shared revision semantics")
