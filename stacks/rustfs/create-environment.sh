#!/usr/bin/env bash

# Usage: stacks/rustfs/create-environment.sh ENVIRONMENT
# Creates the buckets <PROJECT_NAME>-<ENVIRONMENT>-public (anonymous reads of files/* only) and -private, and the user
# <PROJECT_NAME>-<ENVIRONMENT> allowed to use only them, then prints the generated secret key once; it is not stored
# anywhere else. Fails if the user or either bucket already exists.

set -euo pipefail
shopt -s inherit_errexit

SCRIPT_DIR="$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_DIR}/../.."

# Constants/Variables
readonly RC_IMAGE='rustfs/rc:v0.1.38'

# Run
if [[ $# -ne 1 || ! "$1" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]]; then
    echo "Usage: $0 ENVIRONMENT (lowercase letters, digits and single hyphens)" >&2
    exit 1
fi

PROJECT_NAME="$(docker compose config --environment | sed -n 's/^PROJECT_NAME=//p')"
NAME="${PROJECT_NAME}-$1"
# A fixed-size read: `tr </dev/urandom | head` fails under pipefail once head closes the pipe.
SECRET_KEY="$(head -c 30 /dev/urandom | base64 | tr -d '+/=')"
ROOT_ACCESS_KEY="$(docker compose exec -T rustfs cat /run/secrets/RUSTFS_ACCESS_KEY)"
ROOT_SECRET_KEY="$(docker compose exec -T rustfs cat /run/secrets/RUSTFS_SECRET_KEY)"
RUSTFS_CONTAINER_ID="$(docker compose ps -q rustfs)"
export NAME ROOT_ACCESS_KEY ROOT_SECRET_KEY SECRET_KEY

# `-e NAME` without a value passes it from this environment, keeping the keys out of argv. Joining the rustfs container's
# network namespace reaches it on 127.0.0.1 regardless of the compose network name.
docker run --rm -i --network "container:${RUSTFS_CONTAINER_ID}" \
    -e HOME=/tmp -e NAME -e ROOT_ACCESS_KEY -e ROOT_SECRET_KEY -e SECRET_KEY \
    --entrypoint sh "${RC_IMAGE}" -eus <<'EOF'
umask 077
TEMP_DIR="$(mktemp -d)"
trap 'rm -rf -- "${TEMP_DIR}"' EXIT

# jq reads the keys through $ENV and rc reads the alias from the environment, keeping the root keys out of argv and any
# config file.
root_access_key="$(jq -nr '$ENV.ROOT_ACCESS_KEY | @uri')"
root_secret_key="$(jq -nr '$ENV.ROOT_SECRET_KEY | @uri')"
export RC_HOST_rustfs="http://${root_access_key}:${root_secret_key}@127.0.0.1:9000"

set +e
rc --quiet admin user info rustfs "${NAME}" >/dev/null 2>&1
user_info_exit_code=$?
set -e

case "${user_info_exit_code}" in
0)
    echo "Error: user \"${NAME}\" already exists" >&2
    exit 1
    ;;
5) ;; # Not found
*)
    echo "Error: failed to look up user \"${NAME}\"; rc exited with ${user_info_exit_code}" >&2
    exit 1
    ;;
esac

rc --quiet mb "rustfs/${NAME}-public"
rc --quiet mb "rustfs/${NAME}-private"

cat >"${TEMP_DIR}/public-bucket-policy.json" <<JSON
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Principal": { "AWS": ["*"] },
            "Action": ["s3:GetObject"],
            "Resource": ["arn:aws:s3:::${NAME}-public/files/*"]
        }
    ]
}
JSON
rc --quiet anonymous set-json "${TEMP_DIR}/public-bucket-policy.json" "rustfs/${NAME}-public"

cat >"${TEMP_DIR}/user-policy.json" <<JSON
{
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Allow",
            "Action": ["s3:DeleteObject", "s3:GetBucketLocation", "s3:GetObject", "s3:ListBucket", "s3:PutObject"],
            "Resource": [
                "arn:aws:s3:::${NAME}-private",
                "arn:aws:s3:::${NAME}-private/*",
                "arn:aws:s3:::${NAME}-public",
                "arn:aws:s3:::${NAME}-public/*"
            ]
        }
    ]
}
JSON
rc --quiet admin policy create rustfs "${NAME}-files" "${TEMP_DIR}/user-policy.json"

# `user add` only takes the secret key as an argument, so it gets a throwaway one that is replaced through a file.
rc --quiet admin user add rustfs "${NAME}" "$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 40)"
printf '%s' "${SECRET_KEY}" >"${TEMP_DIR}/secret-key"
rc --quiet admin user passwd rustfs "${NAME}" --password-file "${TEMP_DIR}/secret-key"
rc --quiet admin policy attach rustfs "${NAME}-files" --user "${NAME}"
EOF

echo "Buckets: ${NAME}-public, ${NAME}-private"
echo "Access key: ${NAME}"
echo "Secret key: ${SECRET_KEY}"
