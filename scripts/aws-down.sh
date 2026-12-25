#!/usr/bin/env bash
# Removes the AWS deployment, including its data.
source "$(dirname "$0")/lib.sh"
need aws kubectl terraform
export KUBECONFIG=$PWD/.local/eks.kubeconfig

if [[ -z ${SKIP_APPS:-} ]]; then
  kubectl get ns argocd >/dev/null || die "cannot reach the cluster. If your IP address changed, update
  api_allowed_cidrs in infra/terraform.tfvars and run terraform apply. If the cluster or Argo CD was
  never created, run this again with SKIP_APPS=1."
  log "Deleting the applications, so that Kubernetes releases its EBS volumes"
  kubectl -n argocd delete application root --ignore-not-found
  kubectl -n argocd delete application --all --timeout=300s
  no_volumes() { [[ -z $(kubectl get pv -o name) ]]; }
  retry 36 no_volumes || die "EBS volumes are still attached: kubectl get pv"
fi

log "Destroying the infrastructure"
terraform -chdir=infra destroy "$@"
