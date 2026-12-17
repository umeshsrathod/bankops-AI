###############################################################################
# Day 3 - EKS stack: providers
###############################################################################
terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.80"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.35"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
  }

  # backend "s3" {
  #   bucket         = "my-tfstate-bucket"
  #   key            = "platform/eks/terraform.tfstate"
  #   region         = "ap-south-1"
  #   dynamodb_table = "tfstate-lock"
  #   encrypt        = true
  # }
}

provider "aws" {
  region = "ap-south-1"

  default_tags {
    tags = {
      Environment = "prod"
      Project     = "enterprise-eks"
      ManagedBy   = "terraform"
      Owner       = "platform-engineering"
      CostCenter  = "CC-1001"
    }
  }
}

# Talks to the cluster API. The cluster endpoint is PRIVATE ONLY, so the machine
# running `terraform apply` must have a network path into the VPC
# (runner inside the VPC, VPN, Direct Connect, peering or TGW).
# Requires the AWS CLI on the runner for `aws eks get-token`.
provider "kubernetes" {
  host                   = aws_eks_cluster.main.endpoint
  cluster_ca_certificate = base64decode(aws_eks_cluster.main.certificate_authority[0].data)

  exec {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "aws"
    args        = ["eks", "get-token", "--cluster-name", "ent-prod-eks", "--region", "ap-south-1"]
  }
}
