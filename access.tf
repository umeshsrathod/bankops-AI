###############################################################################
# EKS access entries (replaces the aws-auth ConfigMap)
#
# IAM principal -> access entry -> AWS-managed access policy (coarse, per
# namespace or cluster) + optional Kubernetes groups (fine-grained RBAC in rbac.tf).
# Managed node groups get their own EC2_LINUX entry automatically.
###############################################################################

# ----------------------------- Terraform runner ------------------------------
# Without this, the role applying this config cannot talk to the Kubernetes API
# (bootstrap_cluster_creator_admin_permissions = false on the cluster).
resource "aws_eks_access_entry" "terraform" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = data.aws_iam_session_context.current.issuer_arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "terraform" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = aws_eks_access_entry.terraform.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }
}

# ----------------------------- Platform admins -------------------------------
resource "aws_eks_access_entry" "platform_admin" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = aws_iam_role.platform_admin.arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "platform_admin" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = aws_eks_access_entry.platform_admin.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }
}

# ----------------------------- Developers ------------------------------------
# edit in dev + staging, view-only in prod, plus the Kubernetes group
# "ent-developers" used by the ClusterRoleBinding in rbac.tf.
resource "aws_eks_access_entry" "developer" {
  cluster_name      = aws_eks_cluster.main.name
  principal_arn     = aws_iam_role.developer.arn
  type              = "STANDARD"
  kubernetes_groups = ["ent-developers"]
}

resource "aws_eks_access_policy_association" "developer_edit" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = aws_eks_access_entry.developer.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSEditPolicy"

  access_scope {
    type       = "namespace"
    namespaces = ["dev", "staging"]
  }
}

resource "aws_eks_access_policy_association" "developer_view_prod" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = aws_eks_access_entry.developer.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy"

  access_scope {
    type       = "namespace"
    namespaces = ["prod"]
  }
}

# ----------------------------- Read-only (auditors, support) -----------------
resource "aws_eks_access_entry" "readonly" {
  cluster_name      = aws_eks_cluster.main.name
  principal_arn     = aws_iam_role.readonly.arn
  type              = "STANDARD"
  kubernetes_groups = ["ent-readonly"]
}

resource "aws_eks_access_policy_association" "readonly" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = aws_eks_access_entry.readonly.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy"

  access_scope {
    type = "cluster"
  }
}
