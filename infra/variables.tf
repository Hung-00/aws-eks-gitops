variable "region" {
  type    = string
  default = "ap-southeast-1"
}

variable "name" {
  description = "Prefix for the cluster and network."
  type        = string
  default     = "eks-gitops"
}

variable "environment" {
  description = "Must match the TABLE_NAME and QUEUE_NAME suffix in deploy/overlays/eks."
  type        = string
  default     = "prod"
}

variable "kubernetes_version" {
  type    = string
  default = "1.36"
}

variable "admin_principal_arn" {
  description = "IAM user or role that gets cluster-admin through an EKS access entry."
  type        = string
}

variable "api_allowed_cidrs" {
  description = "Addresses allowed to reach the Kubernetes API, for example [\"203.0.113.7/32\"]."
  type        = list(string)

  validation {
    condition     = !contains(var.api_allowed_cidrs, "0.0.0.0/0")
    error_message = "Do not open the Kubernetes API to the whole internet."
  }
}
