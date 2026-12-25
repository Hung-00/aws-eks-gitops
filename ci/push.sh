#!/bin/sh
. "$(dirname "$0")/lib.sh"
case $REGISTRY in
*.dkr.ecr.*.amazonaws.com) # short-lived ECR login from the runner's own IAM role
  region=$(echo "$REGISTRY" | cut -d. -f4)
  aws ecr get-login-password --region "$region" |
    docker login --username AWS --password-stdin "$REGISTRY"
  ;;
esac
docker push "$IMAGE:$TAG"
