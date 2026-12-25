#!/usr/bin/env bash
# Follows the build that jenkins-up.sh started through git and Argo CD into dev, then
# promotes it and follows it into prod.
source "$(dirname "$0")/lib.sh"
need curl python3 kubectl
JOB=http://localhost:8081/job/orders
curl() { command curl -fsS -u "admin:$PASSWORD" "$@"; }
field() { python3 -c "import json,sys; print(json.load(sys.stdin)[\"$1\"])"; }

follow() { # follow <build>: waits for it to end and requires success
  local result
  for _ in $(seq 180); do
    result=$(curl "$JOB/$1/api/json" 2>/dev/null | field result 2>/dev/null) || result=None
    [[ $result == None ]] || break
    sleep 5
  done
  curl "$JOB/$1/consoleText" | tail -25
  [[ $result == SUCCESS ]] || die "build $1 ended with $result"
}

deployed() { kubectl -n "orders-$1" get deploy orders-api -o jsonpath='{.spec.template.spec.containers[0].image}'; }
runs() { # runs <env> <tag>: rolled out, not just requested
  [[ $(deployed "$1") == *":$2" ]] &&
    kubectl -n "orders-$1" rollout status deploy/orders-api --timeout=5s >/dev/null
}

git_auth fetch -q "$GITEA_URL/demo/platform.git" main
TAG=$(git rev-parse --short=12 "$(git log -1 --format=%H --perl-regexp --author='^(?!ci-bot)' FETCH_HEAD)")

log "Waiting for the build"
follow lastBuild
retry 60 runs dev "$TAG" || die "dev runs $(deployed dev), expected $TAG"
echo "ok    dev runs $TAG"
[[ $(deployed prod) != *":$TAG" ]] || die "prod changed without a promotion"
echo "ok    prod is unchanged"

log "Promoting"
number=$(curl "$JOB/api/json" | field nextBuildNumber)
jenkins_post "buildWithParameters?ACTION=promote"
follow "$number"
retry 60 runs prod "$TAG" || die "prod runs $(deployed prod), expected $TAG"
echo "ok    prod runs the same image as dev"
