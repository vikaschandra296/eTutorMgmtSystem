#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 || ( $1 != 16 && $1 != 18 ) ]]; then
    echo "Usage: bash deploy/staging/rehearse.sh {16|18}" >&2
    exit 2
fi
docker compose version >/dev/null
docker info >/dev/null

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
secret_dir="$(mktemp -d)"
project="etutor-rehearsal-pg$1-${secret_dir##*.}"
project="${project,,}"

export ETUTOR_STAGING_PG_MAJOR="$1"
export ETUTOR_STAGING_API_PORT=18080
export ETUTOR_STAGING_IMAGE=etutor-backend:rehearsal-placeholder
export ETUTOR_STAGING_JWT_ISSUER=https://issuer.example.invalid
export ETUTOR_STAGING_JWT_AUDIENCE=etutor-staging-rehearsal
export ETUTOR_STAGING_DB_ADMIN_PASSWORD_FILE="$secret_dir/admin-password"
export ETUTOR_STAGING_DB_API_PASSWORD_FILE="$secret_dir/api-password"

# No host port is needed. The Java test container connects over the DB container's loopback.
compose=(docker compose --project-name "$project"
    -f "$repo_root/deploy/staging/compose.yml" -f "$repo_root/deploy/staging/compose.ci.yml")

cleanup() {
    "${compose[@]}" down --volumes
    rm -f -- "$ETUTOR_STAGING_DB_ADMIN_PASSWORD_FILE" "$ETUTOR_STAGING_DB_API_PASSWORD_FILE"
    rmdir -- "$secret_dir"
}
trap cleanup EXIT

od -An -N24 -tx1 /dev/urandom | tr -d ' \n' > "$ETUTOR_STAGING_DB_ADMIN_PASSWORD_FILE"
printf '%s' unused_in_rehearsal > "$ETUTOR_STAGING_DB_API_PASSWORD_FILE"
chmod a+r "$ETUTOR_STAGING_DB_ADMIN_PASSWORD_FILE"

"${compose[@]}" config --quiet
"${compose[@]}" up -d --wait db
database="$("${compose[@]}" ps -q db)"
cache_mount=()
if [[ -n ${ETUTOR_REHEARSAL_MAVEN_REPOSITORY:-} ]]; then
    mkdir -p "$ETUTOR_REHEARSAL_MAVEN_REPOSITORY"
    cache_mount=(--mount "type=bind,source=$ETUTOR_REHEARSAL_MAVEN_REPOSITORY,target=/maven-repository")
fi
docker run --rm --network "container:$database" --entrypoint bash \
    --user "$(id -u):$(id -g)" "${cache_mount[@]}" \
    --mount "type=bind,source=$repo_root/backend/pom.xml,target=/source/pom.xml,readonly" \
    --mount "type=bind,source=$repo_root/backend/src,target=/source/src,readonly" \
    --mount "type=bind,source=$repo_root/docs/04-database/DB_MIGRATIONS,target=/migrations,readonly" \
    --mount "type=bind,source=$ETUTOR_STAGING_DB_ADMIN_PASSWORD_FILE,target=/run/secrets/db-password,readonly" \
    maven:3.9.12-eclipse-temurin-21 -euc '
        export ETUTOR_MIGRATION_TEST_URL=jdbc:postgresql://localhost:5432/etutor_staging
        export ETUTOR_MIGRATION_TEST_USER=migration_admin
        export ETUTOR_MIGRATION_TEST_PASSWORD="$(cat /run/secrets/db-password)"
        export ETUTOR_MIGRATION_TEST_LOCATION=/migrations
        work="$(mktemp -d)"
        export MAVEN_OPTS="-Duser.home=$work"
        cp -R /source/. "$work/"
        repository=/maven-repository
        if [[ ! -d "$repository" ]]; then repository="$work/maven-repository"; fi
        mvn -B -ntp -Dmaven.repo.local="$repository" -f "$work/pom.xml" \
            -Dtest=FlywayMigrationIT -Dsurefire.failIfNoSpecifiedTests=true test
    '

snapshot() {
    "${compose[@]}" exec -T db psql -X -v ON_ERROR_STOP=1 -U migration_admin -d etutor_staging -At <<'SQL'
SELECT count(*) FROM finance.offline_cash_allocation_config;
SELECT count(*) FROM finance.receipt;
SELECT count(*) FROM finance.journal WHERE status='POSTED';
SELECT count(*) FROM finance.allocation;
SQL
}

before="$(snapshot)"
test "$(wc -l <<< "$before")" -eq 4
if grep -qx '0' <<< "$before"; then
    echo 'Missing expected acceptance data' >&2
    exit 1
fi
"${compose[@]}" rm --stop --force db
"${compose[@]}" up -d --wait db
test "$before" = "$(snapshot)"
"${compose[@]}" run --rm migrate
printf 'PostgreSQL %s passed onboarding, admission, cash allocation and volume persistence.\n' "$1"
