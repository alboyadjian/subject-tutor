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

variable "hosted_zone_domain" {
  type        = string
  description = "Optional DNS domain for a Route 53 public hosted zone managed by this environment (e.g. subject-tutor.example.com). Leave null to skip creating a hosted zone."
  default     = null
}

variable "route53_zone_id" {
  type        = string
  description = "Optional existing Route 53 hosted zone ID to create custom domain records in when hosted_zone_domain is not managed by this environment."
  default     = null
}

variable "domain_name" {
  type        = string
  description = "Optional custom domain name for this environment (e.g. dev.subject-tutor.example.com, www.subject-tutor.example.com, or the zone apex subject-tutor.example.com)."
  default     = null
}

variable "lambda_timeout" {
  type        = number
  description = "Lambda execution timeout in seconds."
  default     = 180
}

variable "memory_size" {
  type        = number
  description = "Lambda memory allocation in MB."
  default     = 512
}

variable "log_retention_days" {
  type        = number
  description = "CloudWatch log retention in days."
  default     = 30
}

variable "oauth_authorize_url" {
  type        = string
  description = "OAuth 2.0 authorization endpoint."
  default     = "https://accounts.google.com/o/oauth2/v2/auth"
}

variable "oauth_token_url" {
  type        = string
  description = "OAuth 2.0 token endpoint."
  default     = "https://oauth2.googleapis.com/token"
}

variable "oauth_userinfo_url" {
  type        = string
  description = "OIDC userinfo endpoint."
  default     = "https://openidconnect.googleapis.com/v1/userinfo"
}

variable "oauth_scopes" {
  type        = string
  description = "Space-separated OAuth scopes."
  default     = "openid email profile"
}
