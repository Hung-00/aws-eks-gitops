#!/usr/bin/env bash
# Removes everything the demo created on this machine.
source "$(dirname "$0")/lib.sh"
docker rm -fv platform-jenkins platform-gitlab platform-gitlab-runner platform-gitea platform-registry 2>/dev/null || true
docker volume rm platform-jenkins 2>/dev/null || true
kind delete cluster --name "$CLUSTER"
rm -rf .local
