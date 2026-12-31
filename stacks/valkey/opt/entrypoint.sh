#!/usr/bin/env bash

set -euo pipefail
shopt -s inherit_errexit

VALKEY_PASSWORD=''

# Compose does not create the secret file when the variable is empty.
if [ -e /run/secrets/VALKEY_PASSWORD ]; then
    VALKEY_PASSWORD="$(</run/secrets/VALKEY_PASSWORD)"
    VALKEY_PASSWORD="${VALKEY_PASSWORD#"${VALKEY_PASSWORD%%[![:space:]]*}"}"
    VALKEY_PASSWORD="${VALKEY_PASSWORD%"${VALKEY_PASSWORD##*[![:space:]]}"}"
fi

if [ -z "${VALKEY_PASSWORD}" ]; then
    echo 'Warning: "VALKEY_PASSWORD" is empty; starting without a password' >&2
    exec docker-entrypoint.sh valkey-server "$@"
fi

if [ "${#VALKEY_PASSWORD}" -lt 64 ]; then
    echo 'Error: "VALKEY_PASSWORD" length must be at least 64 characters' >&2
    exit 1
fi

# Escape for a double-quoted config value.
VALKEY_PASSWORD="${VALKEY_PASSWORD//\\/\\\\}"
VALKEY_PASSWORD="${VALKEY_PASSWORD//\"/\\\"}"

# The trailing `-` reads more config from stdin; --requirepass would expose the password to every host user through ps.
# The image's entrypoint drops root to the valkey user.
exec docker-entrypoint.sh valkey-server "$@" - <<<"requirepass \"${VALKEY_PASSWORD}\""
