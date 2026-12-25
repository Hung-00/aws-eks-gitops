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

This is not free. The EKS control plane, two nodes, the NAT gateway and the volumes are
billed by the hour whether or not anything uses them. Price it for your region in the
[AWS Pricing Calculator](https://calculator.aws) first, and destroy it the same day.

## Steps

```sh
cd infra
cp terraform.tfvars.example terraform.tfvars   # your IAM role and your IP address
terraform init && terraform plan
terraform apply
$(terraform output -raw configure_kubectl)
```

1. Put `terraform output -raw ecr_repository_url` into `newName` in
   `deploy/overlays/eks/kustomization.yaml`, build and push an image
   (`REGISTRY=<account>.dkr.ecr.<region>.amazonaws.com ci/build.sh && ... ci/push.sh`),
   set its tag as `newTag`, and commit.
2. Install Argo CD and the Grafana password as `scripts/bootstrap.sh` does, then
   `kubectl apply -f argocd/root-eks.yaml`.
3. To remove everything, delete the `root` application first so that Kubernetes releases
   its EBS volumes, then run `terraform destroy`.

## Before real production use

- Remote Terraform state (the S3 backend is in a comment in `infra/versions.tf`).
- One NAT gateway per zone.
- An ingress with TLS: the AWS Load Balancer Controller, ACM and Route 53.
- OpenSearch Service, or Elasticsearch with security on. This one has neither
  authentication nor replicas.
- Secrets from AWS Secrets Manager through the External Secrets Operator.
- Prometheus storage that outlives the pod, or Amazon Managed Service for Prometheus.
