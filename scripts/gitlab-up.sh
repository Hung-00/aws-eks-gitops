#!/usr/bin/env bash
# Runs GitLab CE and a runner on http://localhost:8082, creates the project and
# sets its CI/CD variables. Needs about 5 GB of memory on top of the cluster.
source "$(dirname "$0")/lib.sh"
need docker git curl
GITLAB=http://localhost:8082

log "Starting GitLab (the first start takes a few minutes)"
docker inspect platform-gitlab >/dev/null 2>&1 ||
  docker run -d --name platform-gitlab --network "$NETWORK" --network-alias gitlab \
    --shm-size 256m -p 127.0.0.1:8082:80 \
    -e GITLAB_ROOT_PASSWORD="$PASSWORD" \
    -e GITLAB_OMNIBUS_CONFIG="external_url 'http://gitlab'; puma['worker_processes'] = 0;
      sidekiq['concurrency'] = 5; prometheus_monitoring['enable'] = false;
      gitlab_rails['usage_ping_enabled'] = false" \
    gitlab/gitlab-ce:19.7.0-ce.0 >/dev/null
retry 120 curl -fs -o /dev/null "$GITLAB/users/sign_in" || die "GitLab did not start"

log "Creating the project, its variables and a runner"
# An access token valid for one day, created on the server because a new GitLab has none.
TOKEN=$PASSWORD-token
docker exec -i -e TOKEN="$TOKEN" platform-gitlab gitlab-rails runner - <<'RUBY'
root = User.find_by_username('root')
token = root.personal_access_tokens.find_or_initialize_by(name: 'platform-demo')
token.assign_attributes(scopes: %w[api write_repository], expires_at: 1.day.from_now, revoked: false)
token.set_token(ENV['TOKEN'])
token.save!
RUBY
api() { curl -fsS -H "PRIVATE-TOKEN: $TOKEN" "$@"; }

api "$GITLAB/api/v4/projects/root%2Fplatform" >/dev/null 2>&1 ||
  api -X POST "$GITLAB/api/v4/projects" -d name=platform >/dev/null
set_variable() {
  local url=$GITLAB/api/v4/projects/root%2Fplatform/variables
  api -X DELETE "$url/$1" >/dev/null 2>&1 || true
  api -X POST "$url" --data-urlencode "key=$1" --data-urlencode "value=$2" -d "masked=${3:-false}" >/dev/null
}
set_variable GITOPS_REPO_URL http://gitea:3000/demo/platform.git
set_variable GITOPS_USER demo
set_variable GITOPS_PASSWORD "$PASSWORD" true

if ! docker inspect platform-gitlab-runner >/dev/null 2>&1; then
  RUNNER_TOKEN=$(api -X POST "$GITLAB/api/v4/user/runners" \
    -d runner_type=instance_type -d run_untagged=true | sed 's/.*"token":"\([^"]*\)".*/\1/')
  docker run -d --name platform-gitlab-runner --network "$NETWORK" \
    -v /var/run/docker.sock:/var/run/docker.sock gitlab/gitlab-runner:v19.7.0 >/dev/null
  # Jobs use this machine's Docker through the socket, as Jenkins does.
  docker exec platform-gitlab-runner gitlab-runner register --non-interactive \
    --url http://gitlab --token "$RUNNER_TOKEN" --executor docker \
    --docker-image docker:29-cli --docker-network-mode "$NETWORK" \
    --docker-volumes /var/run/docker.sock:/var/run/docker.sock \
    --docker-pull-policy if-not-present
fi

log "Pushing the code, which starts the pipeline"
git -c credential.helper= -c credential.helper="!f() { echo username=root; echo password=$TOKEN; }; f" \
  push -q "$GITLAB/root/platform.git" HEAD:refs/heads/main
echo "$GITLAB/root/platform/-/pipelines  user: root  password: $PASSWORD"
