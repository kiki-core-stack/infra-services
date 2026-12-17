#!/usr/bin/env bash

# Usage: stacks/postgres/create-environment.sh ENVIRONMENT
# Creates the role <PROJECT_NAME>-<ENVIRONMENT> and its own database of the same name, closed to other roles, then prints
# the generated password once; it is not stored anywhere else. Fails if either already exists.

set -euo pipefail
shopt -s inherit_errexit

SCRIPT_DIR="$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_DIR}/../.."

# Functions
run_psql() {
    # The image trusts local socket connections, so the superuser needs no password here.
    docker compose exec -T postgres sh -c 'exec psql -X -q -v ON_ERROR_STOP=1 -U "${POSTGRES_USER}" -d postgres "$@"' sh "$@"
}

# Run
if [[ $# -ne 1 || ! "$1" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]]; then
    echo "Usage: $0 ENVIRONMENT (lowercase letters, digits and single hyphens)" >&2
    exit 1
fi

PROJECT_NAME="$(docker compose config --environment | sed -n 's/^PROJECT_NAME=//p')"
NAME="${PROJECT_NAME}-$1"
# A fixed-size read: `tr </dev/urandom | head` fails under pipefail once head closes the pipe.
PASSWORD="$(head -c 30 /dev/urandom | base64 | tr -d '+/=')"

# Values go through stdin and psql's :'' / :"" quoting, keeping them out of argv and SQL injection.
exists="$(
    run_psql -tA <<EOF
\set name '${NAME}'
SELECT EXISTS (SELECT FROM pg_roles WHERE rolname = :'name') OR EXISTS (SELECT FROM pg_database WHERE datname = :'name');
EOF
)"

if [[ "${exists}" == 't' ]]; then
    echo "Error: role or database \"${NAME}\" already exists" >&2
    exit 1
fi

run_psql <<EOF
\set name '${NAME}'
\set password '${PASSWORD}'
CREATE ROLE :"name" LOGIN PASSWORD :'password';
CREATE DATABASE :"name" OWNER :"name";
REVOKE ALL ON DATABASE :"name" FROM PUBLIC;
EOF

echo "Database: ${NAME}"
echo "Username: ${NAME}"
echo "Password: ${PASSWORD}"
