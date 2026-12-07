# Terraform configuration for a production-ready static website hosted directly from an S3 bucket in ap-south-1, with public website access via bucket policy, and an IAM role plus OIDC provider for GitHub Actions deployments using AWS provider v6.72.0.
# Generated Terraform code for AWS in ap-south-1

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

variable "s3_bucket_static_site_bucket" {
  description = "Name of the S3 bucket to host the static website"
  type        = string
}

provider "aws" {
  region = var.region

  {{block_to_replace_cred}}
}

# S3 bucket for static website hosting
resource "aws_s3_bucket" "static_site" {
  bucket = var.s3_bucket_static_site_bucket

  tags = {
    Environment = "production"
    Name        = var.s3_bucket_static_site_bucket
  }
}

resource "aws_s3_bucket_website_configuration" "static_site" {
  bucket = aws_s3_bucket.static_site.id

  index_document {
    suffix = "index.html"
  }
}

resource "aws_s3_bucket_public_access_block" "static_site" {
  bucket = aws_s3_bucket.static_site.id

  block_public_acls       = true
  block_public_policy     = false
  ignore_public_acls      = true
  restrict_public_buckets = false
}

resource "aws_s3_bucket_policy" "static_site" {
  bucket = aws_s3_bucket.static_site.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "AllowPublicReadForWebsiteContent"
        Effect   = "Allow"
        Principal = "*"
        Action   = [
          "s3:GetObject"
        ]
        Resource = [
          aws_s3_bucket.static_site.arn,
          "${aws_s3_bucket.static_site.arn}/*"
        ]
      }
    ]
  })
}

# IAM OIDC provider for GitHub Actions (token.actions.githubusercontent.com)
resource "aws_iam_openid_connect_provider" "github" {
  client_id_list = [
    "sts.amazonaws.com"
  ]

  thumbprint_list = [
    "6938fd4d98bab03faadb97b34396831e3780aea1"
  ]

  url = "https://token.actions.githubusercontent.com"
}

# IAM role for GitHub Actions deploy using OIDC
resource "aws_iam_role" "github_actions_deploy" {
  name = "github-actions-deploy-static-site"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github.arn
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

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "StaticSiteDeployAccess"
        Effect = "Allow"
        Action = [
          "s3:PutObject",
          "s3:PutObjectAcl",
          "s3:DeleteObject",
          "s3:ListBucket",
          "s3:GetBucketLocation",
          "s3:GetBucketWebsite"
        ]
        Resource = [
          aws_s3_bucket.static_site.arn,
          "${aws_s3_bucket.static_site.arn}/*"
        ]
      }
    ]
  })
}

output "website_endpoint" {
  description = "S3 static website endpoint URL for the static site bucket"
  value       = aws_s3_bucket_website_configuration.static_site.website_endpoint
}

output "deploy_role_arn" {
  description = "ARN of the IAM role assumed by GitHub Actions for deployments"
  value       = aws_iam_role.github_actions_deploy.arn
}

output "static_site_bucket_id" {
  description = "ID of the static website S3 bucket"
  value       = aws_s3_bucket.static_site.id
}

output "static_site_bucket_arn" {
  description = "ARN of the static website S3 bucket"
  value       = aws_s3_bucket.static_site.arn
}

output "github_oidc_provider_arn" {
  description = "ARN of the GitHub Actions OIDC provider"
  value       = aws_iam_openid_connect_provider.github.arn
}

output "static_site_id" {
  description = "ID of aws_s3_bucket_website_configuration.static_site (auto-added by GRAIT)"
  value       = aws_s3_bucket_website_configuration.static_site.id
}

output "s3_bucket_public_access_block_static_site_id" {
  description = "ID of aws_s3_bucket_public_access_block.static_site (auto-added by GRAIT)"
  value       = aws_s3_bucket_public_access_block.static_site.id
}

output "s3_bucket_policy_static_site_id" {
  description = "ID of aws_s3_bucket_policy.static_site (auto-added by GRAIT)"
  value       = aws_s3_bucket_policy.static_site.id
}

output "github_id" {
  description = "ID of aws_iam_openid_connect_provider.github (auto-added by GRAIT)"
  value       = aws_iam_openid_connect_provider.github.id
}

output "github_actions_deploy_id" {
  description = "ID of aws_iam_role.github_actions_deploy (auto-added by GRAIT)"
  value       = aws_iam_role.github_actions_deploy.id
}

output "github_actions_deploy_policy_id" {
  description = "ID of aws_iam_role_policy.github_actions_deploy_policy (auto-added by GRAIT)"
  value       = aws_iam_role_policy.github_actions_deploy_policy.id
}