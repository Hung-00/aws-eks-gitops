# Shared by the pipeline scripts. POSIX sh: the GitLab job image has no bash.
# shellcheck shell=sh disable=SC2034
set -eu
cd "$(dirname "$0")/.."

REGISTRY=${REGISTRY:-localhost:5001}
IMAGE=$REGISTRY/orders-api
TAG=${TAG:-$(git rev-parse --short=12 HEAD)}
BOT_EMAIL=ci-bot@example.com

export DOCKER_BUILDKIT=1
