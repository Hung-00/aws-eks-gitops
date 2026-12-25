#!/usr/bin/env bash
# Deploys to the EKS cluster that `terraform apply` in infra/ created, then checks
# one order against the real DynamoDB and SQS.
source "$(dirname "$0")/lib.sh"
need aws docker kubectl curl git
tf() { terraform -chdir=infra output -raw "$1"; }
REGION=$(tf region)
CLUSTER=$(tf cluster_name)
IMAGE=$(tf ecr_repository_url)
TAG=$(sed -n 's/^    newTag: "\([^"]*\)".*/\1/p' deploy/overlays/eks/kustomization.yaml)
export KUBECONFIG=$PWD/.local/eks.kubeconfig # leaves your own kubectl setup alone
aws eks update-kubeconfig --region "$REGION" --name "$CLUSTER" >/dev/null

log "Pushing orders-api:$TAG to ECR"
if ! aws ecr describe-images --region "$REGION" --repository-name orders-api \
  --image-ids "imageTag=$TAG" >/dev/null 2>&1; then
  aws ecr get-login-password --region "$REGION" |
    docker login --username AWS --password-stdin "${IMAGE%%/*}"
  docker build --platform linux/amd64 --build-arg APP_VERSION="$TAG" -t "$IMAGE:$TAG" app
  docker push -q "$IMAGE:$TAG"
fi

log "Installing Argo CD $ARGOCD_VERSION"
install_argocd

log "Handing over to Argo CD"
# The registry address contains the AWS account id, so it is passed in here instead
# of being committed to a public repository.
patch=$(
  cat <<JSON
{"spec": {"source": {"kustomize": {"patches": [{
  "target": {"kind": "Application", "name": "orders-prod"},
  "patch": "- op: add\n  path: /spec/source/kustomize\n  value:\n    images: ['orders-api=$IMAGE:$TAG']\n"
}]}}}}
JSON
)
kubectl patch --local -f argocd/root-eks.yaml --type merge -p "$patch" -o yaml | kubectl apply -f -
APPS="root monitoring logging orders-prod" scripts/wait.sh

log "Sending one order through DynamoDB and SQS"
trap 'kill $(jobs -p) 2>/dev/null' EXIT
kubectl -n orders-prod port-forward svc/orders-api 18080:80 >/dev/null 2>&1 &
retry 12 curl -fs -o /dev/null http://localhost:18080/healthz || die "orders-api is not reachable"
order=$(curl -fsS http://localhost:18080/api/orders -H 'Content-Type: application/json' \
  -d '{"sku":"monitor","qty":2}' | sed 's/.*"order_id":"\([^"]*\)".*/\1/')
confirmed() {
  [[ $(aws dynamodb get-item --region "$REGION" --table-name orders-prod \
    --key "{\"order_id\":{\"S\":\"$order\"}}" --query Item.status.S --output text) == confirmed ]]
}
retry 12 confirmed || die "order $order was not confirmed"
echo "ok    order $order is confirmed in DynamoDB"
echo "Remove everything with scripts/aws-down.sh. Until then AWS charges by the hour."
