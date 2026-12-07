# Modified Infrastructure
# Modified Terraform Code for AWS in ap-south-1

terraform {
  required_version = ">= 1.14.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "= 6.72.0"
    }
  }
}

variable "region" {
  description = "AWS region where all resources will be created"
  type        = string
}

# NOTE: This variable is now unused after removing the static site S3 bucket,
# but is preserved to keep the inputs contract stable.


provider "aws" {
  region = var.region

  {{block_to_replace_cred}}
}

# IAM role for GitHub Actions deploy using OIDC
# NOTE: This configuration assumes an existing IAM OIDC provider for
# https://token.actions.githubusercontent.com in the account. The role's
# trust policy continues to reference that provider's ARN, which must be
# supplied out-of-band (e.g., via a future refactor using a variable or
# data source if desired). For now, we keep the role as originally defined.
resource "aws_iam_role" "github_actions_deploy" {
  name = "github-actions-deploy-static-site"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          # This implicitly assumes the existing GitHub OIDC provider.
          # The original configuration referenced
          # aws_iam_openid_connect_provider.github.arn.
          Federated = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/token.actions.githubusercontent.com"
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:sub" = "repo:rohit-bangar-grait/grait-test:ref:refs/heads/main",
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "github_actions_deploy_policy" {
  name = "github-actions-deploy-static-site-policy"
  role = aws_iam_role.github_actions_deploy.name

  # NOTE: The original policy granted S3 access to a specific static-site
  # bucket that has now been removed from this configuration. To avoid
  # referencing an undeclared resource while preserving the role and policy
  # for reuse, this policy is temporarily narrowed to an empty Resource list.
  # Adjust these resources when a new deployment target is defined.
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "StaticSiteDeployAccess"
        Effect   = "Allow"
        Action   = [
          "s3:PutObject",
          "s3:PutObjectAcl",
          "s3:DeleteObject",
          "s3:ListBucket",
          "s3:GetBucketLocation",
          "s3:GetBucketWebsite"
        ]
        Resource = []
      }
    ]
  })
}

# Caller identity data source used to build the existing OIDC provider ARN
# referenced in the trust policy above.
data "aws_caller_identity" "current" {}

output "deploy_role_arn" {
  description = "ARN of the IAM role assumed by GitHub Actions for deployments"
  value       = aws_iam_role.github_actions_deploy.arn
}

output "github_actions_deploy_id" {
  description = "ID of aws_iam_role.github_actions_deploy (auto-added by GRAIT)"
  value       = aws_iam_role.github_actions_deploy.id
}

output "github_actions_deploy_policy_id" {
  description = "ID of aws_iam_role_policy.github_actions_deploy_policy (auto-added by GRAIT)"
  value       = aws_iam_role_policy.github_actions_deploy_policy.id
}