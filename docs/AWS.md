# Running it on AWS

**Status: deployed once, on 25 December 2026, in us-east-1.** `terraform apply` created 44
resources, Argo CD brought every application to Synced and Healthy on two Spot nodes, and a
test order went through the real SQS queue and was confirmed in DynamoDB. CI does not
deploy to AWS; it only runs `terraform validate`.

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

About 6 USD a day in us-east-1 if left running, scaled from the first 21 hours of the
December 2026 deployment:

| Item | USD per day |
| --- | --- |
| EKS control plane | 2.40 |
| Two t3.large Spot nodes (the price moves) | 1.42 |
| NAT gateway and its public address | 1.20 |
| 42 GB of gp3 disk | 0.11 |
| EKS audit logs in CloudWatch, about 1.4 GB | 0.69 |
| Data through the NAT gateway, about 5.7 GB | 0.26 |
| ECR, DynamoDB, SQS | not measured, small at this load |

Singapore costs roughly 6 to 8 USD. AWS bills by the hour whether or not anything uses the
cluster, so remove it the same day.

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
