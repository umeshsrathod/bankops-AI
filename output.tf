output "cluster_name" {
  value = aws_eks_cluster.main.name
}

output "cluster_endpoint" {
  value = aws_eks_cluster.main.endpoint
}

output "cluster_version" {
  value = aws_eks_cluster.main.version
}

output "cluster_security_group_id" {
  value = aws_eks_cluster.main.vpc_config[0].cluster_security_group_id
}

output "oidc_provider_arn" {
  value = aws_iam_openid_connect_provider.eks.arn
}

output "node_role_arn" {
  value = aws_iam_role.node.arn
}

output "node_groups" {
  value = { for k, ng in aws_eks_node_group.this : k => ng.node_group_name }
}

output "human_access_roles" {
  value = {
    platform_admin = aws_iam_role.platform_admin.arn
    developer      = aws_iam_role.developer.arn
    readonly       = aws_iam_role.readonly.arn
  }
}

output "kubeconfig_command" {
  description = "Run from a host with a network path to the private endpoint"
  value       = "aws eks update-kubeconfig --name ent-prod-eks --region ap-south-1"
}
