###############################################################################
# EKS control plane
###############################################################################

# Created explicitly so retention + KMS apply (otherwise EKS auto-creates it
# with no expiry and no encryption).
resource "aws_cloudwatch_log_group" "eks" {
  name              = "/aws/eks/ent-prod-eks/cluster"
  retention_in_days = 365
  kms_key_id        = aws_kms_key.eks.arn

  tags = { Name = "ent-prod-eks-control-plane-logs" }
}

resource "aws_eks_cluster" "main" {
  name     = "ent-prod-eks"
  role_arn = aws_iam_role.cluster.arn
  version  = "1.36"

  # We manage vpc-cni / kube-proxy / coredns ourselves as EKS add-ons (addons.tf)
  bootstrap_self_managed_addons = false

  enabled_cluster_log_types = [
    "api",
    "audit",
    "authenticator",
    "controllerManager",
    "scheduler",
  ]

  # API-only auth: IAM -> Kubernetes mapping through access entries, no aws-auth ConfigMap.
  # Creator is NOT silently admin; Terraform's own role gets an explicit entry (access.tf).
  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = false
  }

  vpc_config {
    subnet_ids              = data.aws_subnets.app.ids
    security_group_ids      = [aws_security_group.cluster_extra.id]
    endpoint_private_access = true
    endpoint_public_access  = false
    # To allow a locked-down public endpoint instead, flip to:
    #   endpoint_public_access = true
    #   public_access_cidrs    = ["<your-egress-ip>/32"]
  }

  kubernetes_network_config {
    ip_family         = "ipv4"
    service_ipv4_cidr = "172.20.0.0/16" # must not overlap 10.0.0.0/16
  }

  encryption_config {
    resources = ["secrets"]
    provider {
      key_arn = aws_kms_key.eks.arn
    }
  }

  # Stay on standard support (extended support costs extra per cluster-hour).
  upgrade_policy {
    support_type = "STANDARD"
  }

  tags = { Name = "ent-prod-eks" }

  depends_on = [
    aws_iam_role_policy_attachment.cluster,
    aws_iam_role_policy.cluster_kms,
    aws_cloudwatch_log_group.eks,
    aws_network_acl_rule.app_intra_in,
    aws_network_acl_rule.app_intra_out,
    aws_network_acl_rule.app_api_in,
    aws_network_acl_rule.app_api_out,
    aws_ec2_tag.app_cluster,
    aws_ec2_tag.public_cluster,
  ]
}

###############################################################################
# OIDC provider (IRSA) - kept alongside Pod Identity for charts that still need it
###############################################################################
data "tls_certificate" "oidc" {
  url = aws_eks_cluster.main.identity[0].oidc[0].issuer
}

resource "aws_iam_openid_connect_provider" "eks" {
  url             = aws_eks_cluster.main.identity[0].oidc[0].issuer
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = [data.tls_certificate.oidc.certificates[0].sha1_fingerprint]

  tags = { Name = "ent-prod-eks-oidc" }
}
