#!/bin/sh
# Fails on HIGH or CRITICAL vulnerabilities that already have a fix.
. "$(dirname "$0")/lib.sh"
docker run --rm \
  -v /var/run/docker.sock:/var/run/docker.sock \
  -v platform-trivy-cache:/root/.cache \
  aquasec/trivy:0.77.0 image --quiet --scanners vuln \
  --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 "$IMAGE:$TAG"
