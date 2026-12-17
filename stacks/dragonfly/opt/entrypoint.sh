#!/usr/bin/env bash

set -euo pipefail
shopt -s inherit_errexit

DRAGONFLY_PASSWORD=''

if [ -r /run/secrets/DRAGONFLY_PASSWORD ]; then
    DRAGONFLY_PASSWORD="$(</run/secrets/DRAGONFLY_PASSWORD)"
    DRAGONFLY_PASSWORD="${DRAGONFLY_PASSWORD#"${DRAGONFLY_PASSWORD%%[![:space:]]*}"}"
    DRAGONFLY_PASSWORD="${DRAGONFLY_PASSWORD%"${DRAGONFLY_PASSWORD##*[![:space:]]}"}"

    if [ -z "${DRAGONFLY_PASSWORD}" ]; then
        echo 'Warning: "DRAGONFLY_PASSWORD" is empty; starting without a password' >&2
    fi
else
    echo 'Warning: "/run/secrets/DRAGONFLY_PASSWORD" does not exist or is not readable; starting without a password' >&2
fi

if [ -n "${DRAGONFLY_PASSWORD}" ]; then
    if [ "${#DRAGONFLY_PASSWORD}" -lt 96 ]; then
        echo 'Error: "DRAGONFLY_PASSWORD" length must be at least 96 characters' >&2
        exit 1
    fi

    # Dragonfly reads DFLY_<flag> from the environment; --requirepass would expose it to every host user through ps.
    export DFLY_requirepass="${DRAGONFLY_PASSWORD}"
fi

# The image's entrypoint drops root to the dfly user.
exec entrypoint.sh dragonfly --logtostderr "$@"
