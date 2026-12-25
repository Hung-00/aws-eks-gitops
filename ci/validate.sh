#!/bin/sh
# Renders every kustomization and checks it against the Kubernetes schemas.
. "$(dirname "$0")/lib.sh"
docker build -f ci/validate.Dockerfile .
