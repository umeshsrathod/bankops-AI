###############################################################################
# KMS: envelope encryption of Kubernetes Secrets + control plane log group
###############################################################################
resource "aws_kms_key" "eks" {
  description             = "EKS ent-prod-eks: secrets envelope encryption and control plane logs"
  enable_key_rotation     = true
  deletion_window_in_days = 30

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "EnableRootAccount"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "AllowCloudWatchLogsUse"
        Effect    = "Allow"
        Principal = { Service = "logs.ap-south-1.amazonaws.com" }
        Action = [
          "kms:Encrypt*",
          "kms:Decrypt*",
          "kms:ReEncrypt*",
          "kms:GenerateDataKey*",
          "kms:Describe*",
        ]
        Resource = "*"
        Condition = {
          ArnEquals = {
            "kms:EncryptionContext:aws:logs:arn" = "arn:aws:logs:ap-south-1:${data.aws_caller_identity.current.account_id}:log-group:/aws/eks/ent-prod-eks/cluster"
          }
        }
      }
    ]
  })

  tags = { Name = "ent-prod-eks-kms" }
}

resource "aws_kms_alias" "eks" {
  name          = "alias/ent-prod-eks"
  target_key_id = aws_kms_key.eks.key_id
}
