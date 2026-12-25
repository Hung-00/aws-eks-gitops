#!/usr/bin/env bash
# Builds and starts Jenkins, fully configured, on http://localhost:8081
source "$(dirname "$0")/lib.sh"
need docker

log "Building the Jenkins image"
docker build -q -t platform-jenkins jenkins

log "Starting Jenkins"
docker rm -f platform-jenkins >/dev/null 2>&1 || true
# Jenkins runs docker on this machine through the socket, which amounts to root
# here. Fine for a local demo; a shared Jenkins should build on isolated agents.
docker run -d --name platform-jenkins --network "$NETWORK" \
  -p 127.0.0.1:8081:8080 \
  -v platform-jenkins:/var/jenkins_home \
  -v /var/run/docker.sock:/var/run/docker.sock \
  --group-add "$(docker run --rm -v /var/run/docker.sock:/s docker:29-cli stat -c %g /s)" \
  -e ADMIN_PASSWORD="$PASSWORD" \
  -e GITOPS_PASSWORD="$PASSWORD" \
  -e GITOPS_REPO_URL=http://gitea:3000/demo/platform.git \
  platform-jenkins >/dev/null

retry 36 curl -fs -o /dev/null http://localhost:8081/login || die "Jenkins did not start"

# Jenkins learns the job's parameters and its polling schedule from the Jenkinsfile,
# so they only exist after a first build.
if ! curl -fs -o /dev/null -u "admin:$PASSWORD" http://localhost:8081/job/orders/1/api/json; then
  log "Starting the first build"
  jenkins_post build
fi
echo "http://localhost:8081  user: admin  password: $PASSWORD"
