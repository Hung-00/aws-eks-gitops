#!/bin/sh
# Lint and unit tests, run inside the Dockerfile's test stage.
. "$(dirname "$0")/lib.sh"
docker build --target test app
