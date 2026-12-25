#!/usr/bin/env bash
# Runs the Jenkins job twice, build then promote, and follows the version it
# built through git and Argo CD into dev and prod.
source "$(dirname "$0")/lib.sh"
need curl python3 kubectl
JOB=http://localhost:8081/job/orders
curl() { command curl -fsS -u "admin:$PASSWORD" "$@"; }
field() { python3 -c "import json,sys; print(json.load(sys.stdin)[\"$1\"])"; }

run_job() { # run_job <build|promote>
  local number result
  number=$(curl "$JOB/api/json" | field nextBuildNumber)
  # A crumb is tied to a session, so both requests share a cookie jar.
  local jar crumb
  jar=$(mktemp)
  crumb=$(curl -c "$jar" http://localhost:8081/crumbIssuer/api/json | field crumb)
  curl -b "$jar" -H "Jenkins-Crumb: $crumb" -X POST "$JOB/buildWithParameters?ACTION=$1"
  rm -f "$jar"
  log "Jenkins build #$number ($1)"
  for _ in $(seq 180); do
    result=$(curl "$JOB/$number/api/json" 2>/dev/null | field result 2>/dev/null) || result=None
    [[ $result == None ]] || break
    sleep 5
  done
  curl "$JOB/$number/consoleText" | tail -25
  [[ $result == SUCCESS ]] || die "build #$number ended with $result"
}

deployed() { kubectl -n "orders-$1" get deploy orders-api -o jsonpath='{.spec.template.spec.containers[0].image}'; }
runs() { # runs <env> <tag>: rolled out, not just requested
  [[ $(deployed "$1") == *":$2" ]] &&
    kubectl -n "orders-$1" rollout status deploy/orders-api --timeout=5s >/dev/null
}

git_auth fetch -q "$GITEA_URL/demo/platform.git" main
TAG=$(git rev-parse --short=12 "$(git log -1 --format=%H --perl-regexp --author='^(?!ci-bot)' FETCH_HEAD)")

run_job build
retry 60 runs dev "$TAG" || die "dev runs $(deployed dev), expected $TAG"
echo "ok    dev runs $TAG"
[[ $(deployed prod) != *":$TAG" ]] || die "prod changed without a promotion"
echo "ok    prod is unchanged"

run_job promote
retry 60 runs prod "$TAG" || die "prod runs $(deployed prod), expected $TAG"
echo "ok    prod runs the same image as dev"
