#!/usr/bin/env bash
# A kind cluster plus a local image registry the nodes can pull from.
source "$(dirname "$0")/lib.sh"
need docker kind kubectl

if ! kind get clusters 2>/dev/null | grep -x "$CLUSTER" >/dev/null; then
  log "Creating kind cluster $CLUSTER"
  kind create cluster --name "$CLUSTER" --image "$KIND_NODE_IMAGE" --wait 120s --config - <<YAML
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
containerdConfigPatches:
  - |-
    [plugins."io.containerd.grpc.v1.cri".registry]
      config_path = "/etc/containerd/certs.d"
YAML
fi

log "Starting the registry on $REGISTRY"
docker inspect platform-registry >/dev/null 2>&1 ||
  docker run -d --name platform-registry --network "$NETWORK" --network-alias registry --restart unless-stopped \
    -p 127.0.0.1:5001:5000 registry:3 >/dev/null

# Inside a node "localhost:5001" is the node itself, so send it to the registry.
for node in $(kind get nodes --name "$CLUSTER"); do
  docker exec "$node" mkdir -p "/etc/containerd/certs.d/$REGISTRY"
  echo '[host."http://registry:5000"]' |
    docker exec -i "$node" cp /dev/stdin "/etc/containerd/certs.d/$REGISTRY/hosts.toml"
done
kubectl cluster-info --context "kind-$CLUSTER"
