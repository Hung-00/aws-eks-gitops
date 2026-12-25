#!/bin/sh
. "$(dirname "$0")/lib.sh"
docker build --build-arg APP_VERSION="$TAG" -t "$IMAGE:$TAG" app
