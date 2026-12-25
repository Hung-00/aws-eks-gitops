output "ecr_repository_url" {
  description = "Goes into deploy/overlays/eks/kustomization.yaml as newName."
  value       = aws_ecr_repository.orders.repository_url
}

output "configure_kubectl" {
  value = "aws eks update-kubeconfig --region ${var.region} --name ${aws_eks_cluster.this.name}"
}
