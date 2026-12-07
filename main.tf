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

variable "vpc_cidr" {
  description = "CIDR block for the demo VPC"
  type        = string
}

variable "public_subnet_1_cidr" {
  description = "CIDR block for public subnet 1"
  type        = string
}

variable "public_subnet_2_cidr" {
  description = "CIDR block for public subnet 2"
  type        = string
}

variable "private_subnet_1_cidr" {
  description = "CIDR block for private subnet 1"
  type        = string
}

variable "private_subnet_2_cidr" {
  description = "CIDR block for private subnet 2"
  type        = string
}

variable "ecs_task_cpu" {
  description = "CPU units for the ECS Fargate task definition"
  type        = number
}

variable "ecs_task_memory" {
  description = "Memory (MiB) for the ECS Fargate task definition"
  type        = number
}

provider "aws" {
  region = var.region

  {{block_to_replace_cred}}
}

# Caller identity used for the GitHub OIDC provider ARN below
data "aws_caller_identity" "current" {}

# Existing IAM role for GitHub Actions deploy (preserved)
resource "aws_iam_role" "github_actions_deploy" {
  name = "test-rb-github-actions-deploy-static-site"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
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
        # NOTE: No concrete resources defined yet; update when a target bucket is created.
        Resource = []
      }
    ]
  })
}

############################
# Networking (VPC + Subnets)
############################

resource "aws_vpc" "demo" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "test-rb-vpc"
  }
}

resource "aws_internet_gateway" "demo" {
  vpc_id = aws_vpc.demo.id

  tags = {
    Name = "test-rb-ecs-demo-igw"
  }
}

# Public subnets across 2 AZs
resource "aws_subnet" "public_1" {
  vpc_id                  = aws_vpc.demo.id
  cidr_block              = var.public_subnet_1_cidr
  availability_zone       = "${var.region}a"
  map_public_ip_on_launch = true

  tags = {
    Name = "test-rb-public-1"
  }
}

resource "aws_subnet" "public_2" {
  vpc_id                  = aws_vpc.demo.id
  cidr_block              = var.public_subnet_2_cidr
  availability_zone       = "${var.region}b"
  map_public_ip_on_launch = true

  tags = {
    Name = "test-rb-public-2"
  }
}

# Private subnets across the same 2 AZs
resource "aws_subnet" "private_1" {
  vpc_id            = aws_vpc.demo.id
  cidr_block        = var.private_subnet_1_cidr
  availability_zone = "${var.region}a"

  tags = {
    Name = "test-rb-private-1"
  }
}

resource "aws_subnet" "private_2" {
  vpc_id            = aws_vpc.demo.id
  cidr_block        = var.private_subnet_2_cidr
  availability_zone = "${var.region}b"

  tags = {
    Name = "test-rb-private-2"
  }
}

########################
# Routing (Public / NAT)
########################

# Public route table (internet access via IGW)
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.demo.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.demo.id
  }

  tags = {
    Name = "test-rb-ecs-demo-public-rt"
  }
}

resource "aws_route_table_association" "public_1" {
  subnet_id      = aws_subnet.public_1.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "public_2" {
  subnet_id      = aws_subnet.public_2.id
  route_table_id = aws_route_table.public.id
}

# NAT gateway in one public subnet (baseline hourly cost)
resource "aws_eip" "nat" {
  domain = "vpc"

  tags = {
    Name = "test-rb-ecs-demo-nat-eip"
  }
}

resource "aws_nat_gateway" "demo" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public_1.id

  tags = {
    Name = "test-rb-ecs-demo-nat-gw"
  }

  depends_on = [aws_internet_gateway.demo]
}

# Private route table using the NAT gateway for internet access
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.demo.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.demo.id
  }

  tags = {
    Name = "test-rb-ecs-demo-private-rt"
  }
}

resource "aws_route_table_association" "private_1" {
  subnet_id      = aws_subnet.private_1.id
  route_table_id = aws_route_table.private.id
}

resource "aws_route_table_association" "private_2" {
  subnet_id      = aws_subnet.private_2.id
  route_table_id = aws_route_table.private.id
}

#####################
# Security Groups
#####################

# ALB security group: allow HTTP from internet
resource "aws_security_group" "alb" {
  name        = "test-rb-alb-sg"
  description = "ALB security group allowing HTTP from internet"
  vpc_id      = aws_vpc.demo.id

  ingress {
    description = "HTTP from anywhere"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "test-rb-alb-sg"
  }
}

# ECS service security group: allow HTTP only from ALB SG
resource "aws_security_group" "ecs_service" {
  name        = "test-rb-ecs-sg"
  description = "ECS service SG allowing HTTP only from ALB"
  vpc_id      = aws_vpc.demo.id

  ingress {
    description     = "HTTP from ALB"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "test-rb-ecs-sg"
  }
}

########################
# CloudWatch Log Group
########################

resource "aws_cloudwatch_log_group" "ecs_demo" {
  name              = "/ecs/test-rb-minimal-site"
  retention_in_days = 14

  tags = {
    Name = "test-rb-ecs-minimal-site-demo-logs"
  }
}

########################
# IAM for ECS Fargate
########################

# Execution role: pull images, write logs
resource "aws_iam_role" "ecs_task_execution" {
  name = "test-rb-ecs-task-execution-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "ecs_task_execution_policy" {
  role       = aws_iam_role.ecs_task_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# Task role: minimal (no explicit permissions)
resource "aws_iam_role" "ecs_task" {
  name = "test-rb-ecs-task-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })
}

################
# ECS Resources
################

resource "aws_ecs_cluster" "demo" {
  name = "test-rb-minimal-site-demo-cluster"

  setting {
    name  = "containerInsights"
    value = "disabled"
  }
}

resource "aws_ecs_task_definition" "minimal_site" {
  family                   = "test-rb-minimal-site-task"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = var.ecs_task_cpu
  memory                   = var.ecs_task_memory
  execution_role_arn       = aws_iam_role.ecs_task_execution.arn
  task_role_arn            = aws_iam_role.ecs_task.arn

  container_definitions = jsonencode([
    {
      name      = "minimal-site"
      image     = "rohitbangar/minimal-site:latest"
      essential = true
      portMappings = [
        {
          containerPort = 80
          hostPort      = 80
          protocol      = "tcp"
        }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.ecs_demo.name
          awslogs-region        = var.region
          awslogs-stream-prefix = "ecs"
        }
      }
    }
  ])
}

###########################
# ALB + Target Group
###########################

resource "aws_lb" "demo" {
  name               = "test-rb-minimal-site-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = [aws_subnet.public_1.id, aws_subnet.public_2.id]

  tags = {
    Name = "test-rb-ecs-demo-alb"
  }
}

resource "aws_lb_target_group" "demo" {
  name        = "test-rb-minimal-site-tg"
  port        = 80
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = aws_vpc.demo.id

  health_check {
    protocol            = "HTTP"
    path                = "/"
    matcher             = "200-399"
    healthy_threshold   = 2
    unhealthy_threshold = 2
    interval            = 30
    timeout             = 5
  }

  tags = {
    Name = "test-rb-ecs-demo-tg"
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.demo.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.demo.arn
  }
}

###################
# ECS Fargate Service
###################

resource "aws_ecs_service" "minimal_site" {
  name            = "test-rb-minimal-site-service"
  cluster         = aws_ecs_cluster.demo.id
  task_definition = aws_ecs_task_definition.minimal_site.arn
  launch_type     = "FARGATE"
  desired_count   = 1

  network_configuration {
    subnets          = [aws_subnet.private_1.id, aws_subnet.private_2.id]
    security_groups  = [aws_security_group.ecs_service.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.demo.arn
    container_name   = "minimal-site"
    container_port   = 80
  }

  depends_on = [aws_lb_listener.http]
}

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

output "alb_dns_name" {
  description = "DNS name of the Application Load Balancer serving the demo site"
  value       = aws_lb.demo.dns_name
}

output "ecs_cluster_name" {
  description = "Name of the ECS cluster running the minimal site"
  value       = aws_ecs_cluster.demo.name
}

output "ecs_service_name" {
  description = "Name of the ECS Fargate service for the minimal site"
  value       = aws_ecs_service.minimal_site.name
}

output "ecs_task_definition_arn" {
  description = "ARN of the ECS task definition used by the service"
  value       = aws_ecs_task_definition.minimal_site.arn
}

output "vpc_id" {
  description = "ID of the demo VPC"
  value       = aws_vpc.demo.id
}

output "public_subnet_ids" {
  description = "IDs of the public subnets used by the ALB and NAT gateway"
  value       = [aws_subnet.public_1.id, aws_subnet.public_2.id]
}

output "private_subnet_ids" {
  description = "IDs of the private subnets used by ECS Fargate tasks"
  value       = [aws_subnet.private_1.id, aws_subnet.private_2.id]
}

output "alb_security_group_id" {
  description = "Security group ID for the ALB"
  value       = aws_security_group.alb.id
}

output "ecs_service_security_group_id" {
  description = "Security group ID for the ECS service tasks"
  value       = aws_security_group.ecs_service.id
}

output "cloudwatch_log_group_name" {
  description = "CloudWatch Logs log group used by the ECS task"
  value       = aws_cloudwatch_log_group.ecs_demo.name
}

output "ecs_task_execution_role_arn" {
  description = "IAM role ARN used by ECS tasks for execution (pulling images, writing logs)"
  value       = aws_iam_role.ecs_task_execution.arn
}

output "ecs_task_role_arn" {
  description = "IAM task role ARN (application role) for ECS tasks"
  value       = aws_iam_role.ecs_task.arn
}

output "demo_id" {
  description = "ID of aws_internet_gateway.demo (auto-added by GRAIT)"
  value       = aws_internet_gateway.demo.id
}

output "public_id" {
  description = "ID of aws_route_table.public (auto-added by GRAIT)"
  value       = aws_route_table.public.id
}

output "public_1_id" {
  description = "ID of aws_route_table_association.public_1 (auto-added by GRAIT)"
  value       = aws_route_table_association.public_1.id
}

output "public_2_id" {
  description = "ID of aws_route_table_association.public_2 (auto-added by GRAIT)"
  value       = aws_route_table_association.public_2.id
}

output "nat_id" {
  description = "ID of aws_eip.nat (auto-added by GRAIT)"
  value       = aws_eip.nat.id
}

output "nat_gateway_demo_id" {
  description = "ID of aws_nat_gateway.demo (auto-added by GRAIT)"
  value       = aws_nat_gateway.demo.id
}

output "private_id" {
  description = "ID of aws_route_table.private (auto-added by GRAIT)"
  value       = aws_route_table.private.id
}

output "private_1_id" {
  description = "ID of aws_route_table_association.private_1 (auto-added by GRAIT)"
  value       = aws_route_table_association.private_1.id
}

output "private_2_id" {
  description = "ID of aws_route_table_association.private_2 (auto-added by GRAIT)"
  value       = aws_route_table_association.private_2.id
}

output "ecs_demo_id" {
  description = "ID of aws_cloudwatch_log_group.ecs_demo (auto-added by GRAIT)"
  value       = aws_cloudwatch_log_group.ecs_demo.id
}

output "ecs_task_execution_id" {
  description = "ID of aws_iam_role.ecs_task_execution (auto-added by GRAIT)"
  value       = aws_iam_role.ecs_task_execution.id
}

output "ecs_task_execution_policy_id" {
  description = "ID of aws_iam_role_policy_attachment.ecs_task_execution_policy (auto-added by GRAIT)"
  value       = aws_iam_role_policy_attachment.ecs_task_execution_policy.id
}

output "ecs_task_id" {
  description = "ID of aws_iam_role.ecs_task (auto-added by GRAIT)"
  value       = aws_iam_role.ecs_task.id
}

output "ecs_cluster_demo_id" {
  description = "ID of aws_ecs_cluster.demo (auto-added by GRAIT)"
  value       = aws_ecs_cluster.demo.id
}

output "minimal_site_id" {
  description = "ID of aws_ecs_task_definition.minimal_site (auto-added by GRAIT)"
  value       = aws_ecs_task_definition.minimal_site.id
}

output "lb_demo_id" {
  description = "ID of aws_lb.demo (auto-added by GRAIT)"
  value       = aws_lb.demo.id
}

output "lb_target_group_demo_id" {
  description = "ID of aws_lb_target_group.demo (auto-added by GRAIT)"
  value       = aws_lb_target_group.demo.id
}

output "http_id" {
  description = "ID of aws_lb_listener.http (auto-added by GRAIT)"
  value       = aws_lb_listener.http.id
}

output "ecs_service_minimal_site_id" {
  description = "ID of aws_ecs_service.minimal_site (auto-added by GRAIT)"
  value       = aws_ecs_service.minimal_site.id
}