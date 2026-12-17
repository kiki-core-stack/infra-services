#!/usr/bin/env bash

# Usage: stacks/rabbitmq/create-environment.sh ENVIRONMENT
# Creates the vhost <PROJECT_NAME>-<ENVIRONMENT> and the user of the same name with full permissions on that vhost only,
# then prints the generated password once; it is not stored anywhere else. Fails if either already exists.

set -euo pipefail
shopt -s inherit_errexit

SCRIPT_DIR="$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_DIR}/../.."

# Functions
run_rabbitmqctl() {
    docker compose exec -T rabbitmq rabbitmqctl --quiet "$@"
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

# Captured first: `grep -q` closing the pipe early would fail the pipeline under pipefail.
users="$(run_rabbitmqctl list_users --silent --no-table-headers | cut -f1)"
vhosts="$(run_rabbitmqctl list_vhosts --silent --no-table-headers)"
if grep -Fxq -- "${NAME}" <<<"${users}" || grep -Fxq -- "${NAME}" <<<"${vhosts}"; then
    echo "Error: user or vhost \"${NAME}\" already exists" >&2
    exit 1
fi

run_rabbitmqctl add_vhost "${NAME}"
# Without a password argument, add_user reads it from stdin, keeping it out of argv.
printf '%s' "${PASSWORD}" | run_rabbitmqctl add_user "${NAME}"
run_rabbitmqctl set_permissions --vhost "${NAME}" "${NAME}" '.*' '.*' '.*'

echo "Vhost: ${NAME}"
echo "Username: ${NAME}"
echo "Password: ${PASSWORD}"
