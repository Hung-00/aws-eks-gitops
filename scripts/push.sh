#!/usr/bin/env bash
# Sends your commits to the local Gitea, on top of the pipelines' tag commits.
source "$(dirname "$0")/lib.sh"
git_auth pull --rebase "$GITEA_URL/demo/platform.git" main
git_auth push "$GITEA_URL/demo/platform.git" HEAD:refs/heads/main
