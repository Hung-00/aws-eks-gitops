#!/bin/sh
# Deploys by commit: writes an image tag into an overlay in the GitOps repository.
# Argo CD notices the commit and rolls it out, so CI never holds cluster credentials.
#
#   ci/set-image.sh dev                 deploy the image this pipeline built
#   ci/set-image.sh prod --from dev     promote exactly what dev is running
#
# Needs GITOPS_REPO_URL, GITOPS_USER and GITOPS_PASSWORD.
. "$(dirname "$0")/lib.sh"

env=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# shellcheck disable=SC2016 # expanded by the helper, so the password stays out of argv
helper='!f() { echo "username=$GITOPS_USER"; echo "password=$GITOPS_PASSWORD"; }; f'
git -c credential.helper= -c credential.helper="$helper" \
  clone -q --branch main --config credential.helper="$helper" "$GITOPS_REPO_URL" "$work"
cd "$work"
git config user.name ci-bot
git config user.email "$BOT_EMAIL"

file=deploy/overlays/$env/kustomization.yaml
image=$IMAGE
if [ "${2:-}" = --from ]; then
  source=deploy/overlays/$3/kustomization.yaml
  TAG=$(sed -n 's/^    newTag: "\([^"]*\)".*/\1/p' "$source")
  image=$(sed -n 's/^    newName: \([^ ]*\).*/\1/p' "$source")
fi
[ -n "$TAG" ] || { echo "no tag found" >&2; exit 1; }

sed -i -e "s|^    newName: [^ ]*|    newName: $image|" \
  -e "s|^    newTag: \"[^\"]*\"|    newTag: \"$TAG\"|" "$file"
if git diff --quiet; then
  echo "$env already runs $TAG"
  exit 0
fi
git commit -qam "deploy($env): orders-api $TAG [skip ci]"

# Another pipeline may have pushed in the meantime; replay on top of it.
for _ in 1 2 3; do
  if git push -q origin HEAD:main; then
    echo "$env -> $TAG"
    exit 0
  fi
  git pull -q --rebase origin main
done
echo "could not push to the GitOps repository" >&2
exit 1
