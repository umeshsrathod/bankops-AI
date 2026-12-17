###############################################################################
# Locals + lookups of the Day 2 VPC (found by the Name / Tier tags it created)
###############################################################################
locals {
  cluster_name = "ent-prod-eks"
  k8s_version  = "1.36"
  vpc_cidr     = "10.0.0.0/16"
  region       = "ap-south-1"
}

data "aws_caller_identity" "current" {}

# Turns the assumed-role ARN of whoever runs Terraform into the plain IAM role ARN
# (needed for the EKS access entry).
data "aws_iam_session_context" "current" {
  arn = data.aws_caller_identity.current.arn
}

data "aws_vpc" "main" {
  filter {
    name   = "tag:Name"
    values = ["ent-prod-vpc"]
  }
}

data "aws_subnets" "app" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.main.id]
  }
  filter {
    name   = "tag:Tier"
    values = ["app"]
  }
}

data "aws_subnets" "public" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.main.id]
  }
  filter {
    name   = "tag:Tier"
    values = ["public"]
  }
}

data "aws_subnet" "app" {
  for_each = toset(data.aws_subnets.app.ids)
  id       = each.value
}

data "aws_security_group" "app" {
  vpc_id = data.aws_vpc.main.id
  filter {
    name   = "group-name"
    values = ["ent-prod-app-sg"]
  }
}

data "aws_security_group" "endpoints" {
  vpc_id = data.aws_vpc.main.id
  filter {
    name   = "group-name"
    values = ["ent-prod-vpce-sg"]
  }
}

data "aws_network_acl" "app" {
  vpc_id = data.aws_vpc.main.id
  filter {
    name   = "tag:Name"
    values = ["ent-prod-nacl-app"]
  }
}
