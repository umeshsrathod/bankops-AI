# bankops-AI
# Day 3 - EKS on the Day 2 VPC

## Prerequisites

1. The Day 2 VPC is applied (this stack finds it by tags: `ent-prod-vpc`, `Tier=app|public`,
   `ent-prod-app-sg`, `ent-prod-vpce-sg`, `ent-prod-nacl-app`).
2. The Terraform runner:
   - has the **AWS CLI** installed (the Kubernetes provider calls `aws eks get-token`),
   - has a **network path to the VPC**, because the API endpoint is private only,
   - runs as an IAM role with permissions for: `eks:*`, EC2 (VPC endpoints, launch templates, NACL rules,
     tags, SGs), `iam` on `ent-prod-eks-*` roles plus `iam:CreateOpenIDConnectProvider`, `kms`,
     `logs` and `autoscaling:*` read. Day 2 showed `roleforAIagent` had none of the IAM/KMS ones.

## Apply

```bash
cd eks
terraform init
terraform plan -out tfplan
terraform apply tfplan
```

Expect 20-30 minutes (control plane ~10, node groups ~5-10, add-ons).

## Verify

```bash
aws eks update-kubeconfig --name ent-prod-eks --region ap-south-1
kubectl get nodes -o wide                       # 6 nodes, private IPs, 3 AZs
kubectl get pods -n kube-system                 # aws-node, coredns, kube-proxy, ebs-csi, metrics-server, pod-identity-agent
aws eks list-access-entries --cluster-name ent-prod-eks
kubectl auth can-i create deployments -n dev    # as the developer role: yes
kubectl auth can-i create deployments -n prod   # as the developer role: no
kubectl get networkpolicy -A
```

## Known caveats

- **EBS encryption** uses the AWS-managed key. A customer-managed key needs a key policy / grant for the
  `AWSServiceRoleForAutoScaling` service-linked role, or node launches fail.
- **Default deny** network policies block all pod ingress and egress except DNS. Teams must add allow rules.
- **desired_size** is ignored after creation so an autoscaler can own it.
- Upgrading `version` is a two-step: control plane first, then node groups (roll via the launch template).

