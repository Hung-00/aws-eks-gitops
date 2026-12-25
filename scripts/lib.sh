# Shared settings, sourced by the other scripts.
# shellcheck shell=bash disable=SC2034,SC2016
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

CLUSTER=${CLUSTER:-platform}
NETWORK=kind # kind always creates and uses this Docker network
KIND_NODE_IMAGE=${KIND_NODE_IMAGE:-kindest/node:v1.36.4}
ARGOCD_VERSION=v3.6.7
ARGOCD_MANIFEST=${ARGOCD_MANIFEST:-https://raw.githubusercontent.com/argoproj/argo-cd/$ARGOCD_VERSION/manifests/install.yaml}
REGISTRY=localhost:5001
GITEA_URL=http://localhost:3001

log() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
die() { echo "error: $*" >&2; exit 1; }

need() {
  for tool in "$@"; do
    command -v "$tool" >/dev/null || die "$tool is not installed"
  done
}

# retry <attempts> <command...>, five seconds apart
retry() {
  local attempts=$1 i
  shift
  for ((i = 1; i <= attempts; i++)); do
    "$@" && return 0
    sleep 5
  done
  return 1
}

# One random password per checkout, shared by the local Gitea, Jenkins and Grafana.
mkdir -p .local
if [[ ! -s .local/password ]]; then
  (umask 077 && head -c 18 /dev/urandom | base64 | tr '+/' 'ab' >.local/password)
fi
PASSWORD=$(<.local/password)

git_auth() { # git with the Gitea login, kept out of URLs and .git/config
  GITOPS_USER=demo GITOPS_PASSWORD=$PASSWORD git \
    -c credential.helper= \
    -c credential.helper='!f() { echo "username=$GITOPS_USER"; echo "password=$GITOPS_PASSWORD"; }; f' "$@"
}

jenkins_post() { # jenkins_post <path below the job>
  # A crumb is tied to a session, so both requests share a cookie jar.
  local url=http://localhost:8081 jar crumb
  jar=$(mktemp)
  crumb=$(curl -fsS -u "admin:$PASSWORD" -c "$jar" "$url/crumbIssuer/api/json" |
    sed 's/.*"crumb":"\([^"]*\)".*/\1/')
  curl -fsS -u "admin:$PASSWORD" -b "$jar" -H "Jenkins-Crumb: $crumb" -X POST "$url/job/orders/$1"
  rm -f "$jar"
}

install_argocd() { # and the Grafana password, which must exist before Grafana starts
  kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
  kubectl apply -n argocd --server-side --force-conflicts -f "$ARGOCD_MANIFEST" >/dev/null
  kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -
  kubectl create secret generic grafana-admin -n monitoring \
    --from-literal=password="$PASSWORD" --dry-run=client -o yaml | kubectl apply -f -
  local app
  for app in argocd-repo-server argocd-server argocd-applicationset-controller; do
    kubectl -n argocd rollout status "deploy/$app" --timeout=300s
  done
}
