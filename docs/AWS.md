# Running it on AWS

**Status: written and validated, never applied.** `terraform validate` runs in CI. Nobody
has created this cluster yet, so expect to fix things on the first real run.

![AWS infrastructure](images/aws.svg)

| Local | AWS | Defined in |
| --- | --- | --- |
| kind | EKS with a Spot node group across two zones | `infra/eks.tf` |
| Local registry | ECR, immutable tags, scan on push | `infra/app.tf` |
| Moto | DynamoDB table, SQS queue and dead-letter queue | `infra/app.tf` |
| Placeholder keys for Moto | EKS Pod Identity, one role limited to that table and queue | `infra/app.tf` |
| `deploy/overlays/prod` | `deploy/overlays/eks`, which adds an autoscaler | `deploy/overlays` |
| `argocd/root-local.yaml` | `argocd/root-eks.yaml`, which reads this GitHub repository | `argocd` |

## Cost

About 6 to 8 USD a day in Singapore if left running, at December 2026 prices: 2.40 for the
EKS control plane, 1.54 for the NAT gateway and its address, about 1.90 for two t3.large
Spot nodes, and the rest for disks, logs and traffic. It is billed by the hour whether or
not anything uses it, so remove it the same day.

## Steps

You need Terraform, the AWS CLI, kubectl, Docker and bash (Git Bash works on Windows).

```sh
cd infra
cp terraform.tfvars.example terraform.tfvars   # your IAM user or role, and your IP address
terraform init
terraform plan -out plan.tfplan && terraform apply plan.tfplan   # about 15 minutes
cd ..
scripts/aws-deploy.sh   # pushes the image, installs Argo CD, checks one real order
scripts/aws-down.sh     # removes everything, including the data
```

Terraform state is a local file in `infra/`. Keep it until `aws-down.sh` has finished:
without it, everything has to be deleted by hand.

Argo CD reads this GitHub repository, so a change reaches the cluster once it is on `main`.

## Before real production use

- Remote Terraform state (the S3 backend is in a comment in `infra/versions.tf`).
- One NAT gateway per zone.
- An ingress with TLS: the AWS Load Balancer Controller, ACM and Route 53.
- OpenSearch Service, or Elasticsearch with security on. This one has neither
  authentication nor replicas.
- Secrets from AWS Secrets Manager through the External Secrets Operator.
- Prometheus storage that outlives the pod, or Amazon Managed Service for Prometheus.
