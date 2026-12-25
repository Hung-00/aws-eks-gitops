#!/usr/bin/env bash
# Installs Argo CD into the current cluster and hands everything else over to it.
source "$(dirname "$0")/lib.sh"
need docker kubectl git
[[ -z $(git status --porcelain) ]] || die "commit your changes first: Argo CD deploys what is in git"

log "Building and pushing the images that git asks for"
sed -n 's/^    newTag: "\([^"]*\)".*/\1/p' deploy/overlays/{dev,prod}/kustomization.yaml | sort -u | while read -r tag; do
  docker build -q --build-arg APP_VERSION="$tag" -t "$REGISTRY/orders-api:$tag" app
  docker push -q "$REGISTRY/orders-api:$tag"
done

log "Starting Gitea, the git server Argo CD watches"
docker inspect platform-gitea >/dev/null 2>&1 ||
  docker run -d --name platform-gitea --network "$NETWORK" --network-alias gitea --restart unless-stopped \
    -p 127.0.0.1:3001:3000 \
    -e GITEA__security__INSTALL_LOCK=true \
    -e GITEA__repository__ENABLE_PUSH_CREATE_USER=true \
    -e GITEA__repository__DEFAULT_PUSH_CREATE_PRIVATE=false \
    gitea/gitea:28.5.0 >/dev/null
retry 24 curl -fs -o /dev/null "$GITEA_URL/api/healthz" || die "Gitea did not start"
docker exec -u git platform-gitea gitea admin user list | grep -w demo >/dev/null ||
  docker exec -u git platform-gitea gitea admin user create --admin --username demo \
    --password "$PASSWORD" --email demo@example.com --must-change-password=false >/dev/null
# The pipelines commit image tags to this copy, so only create it, never overwrite it.
if git_auth ls-remote --exit-code "$GITEA_URL/demo/platform.git" main >/dev/null 2>&1; then
  echo "Gitea already has the repository. Push new work with scripts/push.sh"
else
  git_auth push -q "$GITEA_URL/demo/platform.git" HEAD:refs/heads/main
fi

log "Installing Argo CD $ARGOCD_VERSION"
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd --server-side --force-conflicts -f "$ARGOCD_MANIFEST" >/dev/null
kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -
kubectl create secret generic grafana-admin -n monitoring \
  --from-literal=password="$PASSWORD" --dry-run=client -o yaml | kubectl apply -f -
for app in argocd-repo-server argocd-server argocd-applicationset-controller; do
  kubectl -n argocd rollout status "deploy/$app" --timeout=300s
done

log "Handing over to Argo CD"
kubectl apply -f argocd/root-local.yaml
echo "Argo CD now creates the rest. Follow it with: scripts/wait.sh"
