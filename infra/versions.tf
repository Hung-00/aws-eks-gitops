terraform {
  required_version = ">= 1.8"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Local state is enough to read and plan this demo. Before anyone else uses it:
  # backend "s3" { bucket = "...", key = "eks-gitops/terraform.tfstate", use_lockfile = true }
  # (use_lockfile needs Terraform 1.10 or later)
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = var.name
      ManagedBy = "terraform"
    }
  }
}
