###############################################################################
# Managed node groups - private app subnets only, 3 AZs
###############################################################################
locals {
  node_groups = {
    # Core add-ons / platform components
    system = {
      instance_types = ["m6i.large"]
      capacity_type  = "ON_DEMAND"
      min_size       = 3
      max_size       = 6
      desired_size   = 3
      disk_size_gb   = 50
      labels         = { "ent/node-role" = "system" }
      taints         = []
    }

    # Main application capacity
    workload = {
      instance_types = ["m6i.xlarge"]
      capacity_type  = "ON_DEMAND"
      min_size       = 3
      max_size       = 12
      desired_size   = 3
      disk_size_gb   = 100
      labels         = { "ent/node-role" = "workload" }
      taints         = []
    }

    # Interruptible capacity - pods must tolerate the taint to land here
    spot = {
      instance_types = ["m6i.xlarge", "m5.xlarge", "m6a.xlarge", "c6i.xlarge"]
      capacity_type  = "SPOT"
      min_size       = 0
      max_size       = 10
      desired_size   = 0
      disk_size_gb   = 100
      labels         = { "ent/node-role" = "spot" }
      taints = [
        { key = "ent/capacity", value = "spot", effect = "NO_SCHEDULE" }
      ]
    }
  }
}

resource "aws_launch_template" "node" {
  for_each = local.node_groups

  name_prefix            = "ent-prod-eks-${each.key}-"
  update_default_version = true

  # Cluster primary SG (node <-> control plane) + Day 2 app SG (ALB:8080, DB:5432)
  vpc_security_group_ids = [
    aws_eks_cluster.main.vpc_config[0].cluster_security_group_id,
    data.aws_security_group.app.id,
  ]

  # IMDSv2 only, hop limit 1: pods cannot reach the instance metadata service
  # (blocks credential theft from the node role). Host-network system pods are unaffected.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
    instance_metadata_tags      = "disabled"
  }

  monitoring {
    enabled = true
  }

  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      volume_size           = each.value.disk_size_gb
      volume_type           = "gp3"
      iops                  = 3000
      throughput            = 125
      encrypted             = true # AWS-managed EBS key; see README for the CMK caveat
      delete_on_termination = true
    }
  }

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name      = "ent-prod-eks-${each.key}"
      NodeGroup = each.key
    }
  }

  tag_specifications {
    resource_type = "volume"
    tags = {
      Name      = "ent-prod-eks-${each.key}-root"
      NodeGroup = each.key
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_eks_node_group" "this" {
  for_each = local.node_groups

  cluster_name    = aws_eks_cluster.main.name
  node_group_name = "ent-prod-${each.key}"
  node_role_arn   = aws_iam_role.node.arn
  subnet_ids      = data.aws_subnets.app.ids # private; no public IPs

  ami_type       = "AL2023_x86_64_STANDARD"
  capacity_type  = each.value.capacity_type
  instance_types = each.value.instance_types

  launch_template {
    id      = aws_launch_template.node[each.key].id
    version = aws_launch_template.node[each.key].latest_version
  }

  scaling_config {
    min_size     = each.value.min_size
    max_size     = each.value.max_size
    desired_size = each.value.desired_size
  }

  update_config {
    max_unavailable_percentage = 33
  }

  labels = each.value.labels

  dynamic "taint" {
    for_each = each.value.taints
    content {
      key    = taint.value.key
      value  = taint.value.value
      effect = taint.value.effect
    }
  }

  tags = { Name = "ent-prod-eks-${each.key}" }

  # Cluster autoscaler / Karpenter owns desired_size after creation
  lifecycle {
    ignore_changes = [scaling_config[0].desired_size]
  }

  # Nodes need networking + identity add-ons in place to become Ready
  depends_on = [
    aws_iam_role_policy_attachment.node_worker,
    aws_iam_role_policy_attachment.node_ecr,
    aws_iam_role_policy_attachment.node_ssm,
    aws_eks_addon.pod_identity_agent,
    aws_eks_addon.vpc_cni,
    aws_eks_addon.kube_proxy,
    aws_vpc_endpoint.extra,
  ]
}
