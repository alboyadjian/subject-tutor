variable "project" {
  type        = string
  description = "Project name, used as a prefix for resource names."
}

variable "environment" {
  type        = string
  description = "Deployment environment (dev, prod)."
}

variable "aws_region" {
  type        = string
  description = "AWS region the stack deploys to."
}
