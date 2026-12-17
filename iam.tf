###############################################################################
# IAM
###############################################################################

# ----------------------------- Cluster (control plane) role ------------------
resource "aws_iam_role" "cluster" {
  name = "ent-prod-eks-cluster-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "eks.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "cluster" {
  role       = aws_iam_role.cluster.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy"
}

# Lets the control plane use the CMK for secrets envelope encryption.
resource "aws_iam_role_policy" "cluster_kms" {
  name = "ent-prod-eks-cluster-kms"
  role = aws_iam_role.cluster.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["kms:Encrypt", "kms:Decrypt", "kms:ListGrants", "kms:DescribeKey"]
      Resource = aws_kms_key.eks.arn
    }]
  })
}

# ----------------------------- Worker node role ------------------------------
resource "aws_iam_role" "node" {
  name = "ent-prod-eks-node-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "node_worker" {
  role       = aws_iam_role.node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
}

resource "aws_iam_role_policy_attachment" "node_ecr" {
  role       = aws_iam_role.node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

# SSM Session Manager instead of SSH / bastions (ssm endpoints exist in the VPC).
resource "aws_iam_role_policy_attachment" "node_ssm" {
  role       = aws_iam_role.node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# NOTE: AmazonEKS_CNI_Policy is deliberately NOT on the node role.
# The VPC CNI gets its permissions through EKS Pod Identity (below).

# ----------------------------- EKS Pod Identity roles ------------------------
locals {
  pod_identity_trust = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "pods.eks.amazonaws.com" }
      Action    = ["sts:AssumeRole", "sts:TagSession"]
    }]
  })
}

resource "aws_iam_role" "vpc_cni" {
  name               = "ent-prod-eks-vpc-cni-role"
  assume_role_policy = local.pod_identity_trust
}

resource "aws_iam_role_policy_attachment" "vpc_cni" {
  role       = aws_iam_role.vpc_cni.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
}

resource "aws_iam_role" "ebs_csi" {
  name               = "ent-prod-eks-ebs-csi-role"
  assume_role_policy = local.pod_identity_trust
}

resource "aws_iam_role_policy_attachment" "ebs_csi" {
  role       = aws_iam_role.ebs_csi.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
}

# ----------------------------- Human access roles (mapped in access.tf) ------
# Anyone in this account who is ALLOWED sts:AssumeRole on these can use them.
# Tighten the trust (specific SSO roles, MFA condition) for real use.
locals {
  human_trust = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
      Action    = "sts:AssumeRole"
    }]
  })

  # Lets the human roles run `aws eks update-kubeconfig`.
  human_describe_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["eks:DescribeCluster", "eks:ListClusters"]
      Resource = "*"
    }]
  })
}

resource "aws_iam_role" "platform_admin" {
  name               = "ent-prod-eks-platform-admin"
  assume_role_policy = local.human_trust
}

resource "aws_iam_role_policy" "platform_admin" {
  name   = "eks-describe"
  role   = aws_iam_role.platform_admin.id
  policy = local.human_describe_policy
}

resource "aws_iam_role" "developer" {
  name               = "ent-prod-eks-developer"
  assume_role_policy = local.human_trust
}

resource "aws_iam_role_policy" "developer" {
  name   = "eks-describe"
  role   = aws_iam_role.developer.id
  policy = local.human_describe_policy
}

resource "aws_iam_role" "readonly" {
  name               = "ent-prod-eks-readonly"
  assume_role_policy = local.human_trust
}

resource "aws_iam_role_policy" "readonly" {
  name   = "eks-describe"
  role   = aws_iam_role.readonly.id
  policy = local.human_describe_policy
}
