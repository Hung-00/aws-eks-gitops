#!/usr/bin/env bash
# Waits until every Argo CD application is synced and healthy.
source "$(dirname "$0")/lib.sh"
read -ra apps <<<"${APPS:-root aws-local monitoring logging orders-dev orders-prod}"

all_ready() {
  local app state ready=0
  for app in "${apps[@]}"; do
    state=$(kubectl -n argocd get application "$app" \
      -o jsonpath='{.status.sync.status}/{.status.health.status}' 2>/dev/null) || state=missing
    printf '%s=%s  ' "$app" "$state"
    [[ $state == Synced/Healthy ]] || ready=1
  done
  echo
  return $ready
}
retry "${ATTEMPTS:-120}" all_ready || die "some applications are not ready"
