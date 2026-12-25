# aws-eks-gitops

[![ci](https://github.com/Hung-00/aws-eks-gitops/actions/workflows/ci.yml/badge.svg)](https://github.com/Hung-00/aws-eks-gitops/actions/workflows/ci.yml)
[![e2e](https://github.com/Hung-00/aws-eks-gitops/actions/workflows/e2e.yml/badge.svg)](https://github.com/Hung-00/aws-eks-gitops/actions/workflows/e2e.yml)

A small order service and the platform that ships and watches it: Jenkins or GitLab CI
builds the image, Argo CD deploys it from git, and Prometheus, Grafana and ELK show how
it behaves. It uses DynamoDB and SQS, and comes with Terraform for EKS.

The whole thing runs on a laptop for free. [Hướng dẫn tiếng Việt](docs/GUIDE.vi.md).

![Architecture](docs/images/architecture.svg)

Edit the diagrams by opening [`architecture.drawio`](docs/images/architecture.drawio) in
[draw.io](https://app.diagrams.net).

## What is in it

| Tool | What it does here | Where |
| --- | --- | --- |
| Kubernetes | Runs dev and prod with probes, disruption budget and network policies | [`deploy/`](deploy) |
| Argo CD | Deploys everything from git and reverts manual changes | [`argocd/`](argocd) |
| Jenkins | Pipeline, with Jenkins itself configured as code | [`Jenkinsfile`](Jenkinsfile), [`jenkins/`](jenkins) |
| GitLab CI | The same pipeline, calling the same scripts | [`.gitlab-ci.yml`](.gitlab-ci.yml), [`ci/`](ci) |
| Prometheus, Alertmanager, Grafana | Metrics, four alerts with unit tests, one dashboard | [`platform/monitoring/`](platform/monitoring) |
| Elasticsearch, Logstash, Kibana, Filebeat | Searchable JSON logs, linked by request id | [`platform/logging/`](platform/logging) |
| Terraform | EKS, ECR, VPC, DynamoDB, SQS, IAM | [`infra/`](infra) |

## What has been run

| Part | Status |
| --- | --- |
| Kubernetes, Argo CD, monitoring, ELK, Jenkins | Runs on a kind cluster in the [e2e workflow](https://github.com/Hung-00/aws-eks-gitops/actions/workflows/e2e.yml) on every push |
| GitLab CI | Run by hand on a local GitLab CE 19.7: build, deploy to dev, promote to prod |
| DynamoDB and SQS | Locally and in CI through the [Moto](https://github.com/getmoto/moto) emulator, on EKS the real services |
| Terraform, EKS, ECR, Pod Identity | Deployed once to us-east-1 on 25 December 2026 and checked with a real order; see [docs/AWS.md](docs/AWS.md). CI only validates it |

## Run it

You need Docker with about 8 GB of memory, [kind](https://kind.sigs.k8s.io), kubectl, git,
curl and python3. On Windows, use WSL 2.

```sh
scripts/cluster-up.sh    # kind cluster and image registry
scripts/bootstrap.sh     # Gitea and Argo CD, which then deploys the rest
scripts/wait.sh          # until everything is healthy, a few minutes
scripts/verify.sh        # checks each tool by what it does
scripts/jenkins-up.sh    # Jenkins on http://localhost:8081
scripts/gitlab-up.sh     # optional, needs 5 GB more: GitLab on http://localhost:8082
scripts/down.sh          # removes all of it
```

The password for Jenkins, Gitea and Grafana is generated into `.local/password`. To open
the dashboards:

```sh
kubectl -n monitoring port-forward svc/grafana 3000       # admin, see .local/password
kubectl -n logging port-forward svc/kibana 5601
kubectl -n argocd port-forward svc/argocd-server 8080:443 # admin, password:
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d
```

| Grafana | Kibana |
| --- | --- |
| ![Grafana dashboard](docs/images/grafana.png) | ![Kibana logs](docs/images/kibana.png) |

## How a change reaches prod

1. A push starts Jenkins or GitLab CI. It runs the tests, validates the manifests, then
   builds, scans and pushes an image tagged with the commit.
2. The pipeline commits that tag to `deploy/overlays/dev`. Argo CD sees the commit and
   rolls it out.
3. Someone starts the promote step. It copies the tag dev is running to
   `deploy/overlays/prod`, so prod gets the same image and nothing is rebuilt.
4. To roll back, revert the commit.

## Design choices

- **CI has no access to the cluster.** It can only commit to git, and Argo CD pulls. A
  leaked CI credential cannot run anything in the cluster directly.
- **The pipelines are thin.** The steps are scripts in `ci/`, so Jenkins and GitLab CI
  cannot drift apart and any step can be run by hand.
- **No stored AWS keys.** On EKS the pods get a role through Pod Identity, limited to one
  table and one queue.
- **Repeated messages are safe.** SQS can deliver twice, so the worker only confirms an
  order that is still pending.
- **Plain manifests for monitoring and logging**, not the Helm charts. They are short
  enough to read in full. A real cluster would use `kube-prometheus-stack` and ECK.

## Known limits

- The API writes to DynamoDB and then to SQS. If the second call fails, the order stays
  pending. DynamoDB Streams would close that gap.
- Elasticsearch has no login and one node. Prometheus loses its data when its pod restarts.
- Jenkins and GitLab jobs use the host's Docker socket, which is root on that machine.
  Shared CI needs isolated build agents.
- Alerts appear in Alertmanager, but nothing sends them on to Slack or email.

More: [runbook](docs/RUNBOOK.md), [running it on AWS](docs/AWS.md).
