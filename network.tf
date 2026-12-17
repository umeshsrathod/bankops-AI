###############################################################################
# Network wiring for EKS on top of the Day 2 VPC
###############################################################################

# ----------------------------- Security group: API server access -------------
# Extra SG attached to the control plane ENIs. Opens the private API endpoint
# (443) to everything inside the VPC. Narrow the CIDR to your runner / VPN range
# if you want it tighter.
resource "aws_security_group" "cluster_extra" {
  name        = "ent-prod-eks-cluster-extra-sg"
  description = "EKS control plane ENIs - HTTPS API access from inside the VPC"
  vpc_id      = data.aws_vpc.main.id

  tags = { Name = "ent-prod-eks-cluster-extra-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "cluster_api_from_vpc" {
  security_group_id = aws_security_group.cluster_extra.id
  description       = "kube-apiserver from VPC"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "10.0.0.0/16"
}

# Worker nodes attach THREE security groups via the launch template:
#   1. EKS-managed cluster primary SG (self-referencing, node <-> control plane)
#   2. ent-prod-app-sg from Day 2 (already allows ALB -> 8080, egress to DB 5432)
# Pods use the node's primary ENI SGs (VPC CNI default), so ALB -> pod:8080 and
# pod -> RDS:5432 work without opening anything new.

# ----------------------------- NACL changes (app subnets) --------------------
# The Day 2 app NACL only allows TCP ephemeral/8080/443/5432. EKS needs more:
#  - pod <-> pod and node <-> node across AZs use UDP (CoreDNS :53), ICMP, etc.
#  - kubelet / control-plane ENIs live in these same subnets
# NACLs are stateless, so both directions are needed.
locals {
  app_cidrs = sort([for s in data.aws_subnet.app : s.cidr_block])
}

resource "aws_network_acl_rule" "app_intra_in" {
  for_each = { for i, c in local.app_cidrs : tostring(i) => c }

  network_acl_id = data.aws_network_acl.app.id
  rule_number    = 200 + tonumber(each.key)
  egress         = false
  protocol       = "-1"
  rule_action    = "allow"
  cidr_block     = each.value
}

resource "aws_network_acl_rule" "app_intra_out" {
  for_each = { for i, c in local.app_cidrs : tostring(i) => c }

  network_acl_id = data.aws_network_acl.app.id
  rule_number    = 200 + tonumber(each.key)
  egress         = true
  protocol       = "-1"
  rule_action    = "allow"
  cidr_block     = each.value
}

# kube-apiserver (private endpoint ENIs sit in the app subnets) reachable from the VPC.
resource "aws_network_acl_rule" "app_api_in" {
  network_acl_id = data.aws_network_acl.app.id
  rule_number    = 210
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = "10.0.0.0/16"
  from_port      = 443
  to_port        = 443
}

resource "aws_network_acl_rule" "app_api_out" {
  network_acl_id = data.aws_network_acl.app.id
  rule_number    = 210
  egress         = true
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = "10.0.0.0/16"
  from_port      = 1024
  to_port        = 65535
}

# ----------------------------- Extra interface endpoints ---------------------
# Day 2 already created ssm, ssmmessages, ec2messages, ecr.*, logs, kms,
# secretsmanager, sts, monitoring. EKS additionally wants these so nodes,
# Pod Identity and load balancer controllers keep working with NAT down.
locals {
  extra_interface_endpoints = toset(["eks", "eks-auth", "ec2", "elasticloadbalancing"])
}

resource "aws_vpc_endpoint" "extra" {
  for_each = local.extra_interface_endpoints

  vpc_id              = data.aws_vpc.main.id
  service_name        = "com.amazonaws.ap-south-1.${each.key}"
  vpc_endpoint_type   = "Interface"
  private_dns_enabled = true

  subnet_ids         = data.aws_subnets.app.ids
  security_group_ids = [data.aws_security_group.endpoints.id]

  tags = { Name = "ent-prod-vpce-${each.key}" }
}

# ----------------------------- Subnet tags for load balancer discovery -------
resource "aws_ec2_tag" "app_internal_elb" {
  for_each    = toset(data.aws_subnets.app.ids)
  resource_id = each.value
  key         = "kubernetes.io/role/internal-elb"
  value       = "1"
}

resource "aws_ec2_tag" "app_cluster" {
  for_each    = toset(data.aws_subnets.app.ids)
  resource_id = each.value
  key         = "kubernetes.io/cluster/ent-prod-eks"
  value       = "shared"
}

resource "aws_ec2_tag" "public_elb" {
  for_each    = toset(data.aws_subnets.public.ids)
  resource_id = each.value
  key         = "kubernetes.io/role/elb"
  value       = "1"
}

resource "aws_ec2_tag" "public_cluster" {
  for_each    = toset(data.aws_subnets.public.ids)
  resource_id = each.value
  key         = "kubernetes.io/cluster/ent-prod-eks"
  value       = "shared"
}
