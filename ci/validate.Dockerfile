# A build that only succeeds if the manifests are valid. Nothing is kept from it.
FROM golang:1.27-alpine
RUN go install github.com/yannh/kubeconform/cmd/kubeconform@v0.8.0
COPY --from=rancher/kubectl:v1.36.2 /bin/kubectl /usr/local/bin/kubectl
WORKDIR /src
COPY deploy deploy
COPY platform platform
COPY argocd argocd
RUN set -eu; \
    for dir in deploy/overlays/* platform/* argocd/overlays/*; do \
      echo "== $dir"; \
      kubectl kustomize "$dir" >/tmp/out.yaml; \
      kubeconform -strict -summary -kubernetes-version 1.36.0 \
        -schema-location default \
        -schema-location 'https://raw.githubusercontent.com/datreeio/CRDs-catalog/main/{{.Group}}/{{.ResourceKind}}_{{.ResourceAPIVersion}}.json' \
        /tmp/out.yaml; \
    done
COPY --from=prom/prometheus:v3.13.7 /bin/promtool /usr/local/bin/promtool
RUN cd platform/monitoring && promtool check config --syntax-only prometheus.yml && promtool test rules alerts_test.yml
