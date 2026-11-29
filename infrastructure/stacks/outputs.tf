output "name_prefix" {
  description = "Prefix for resource names in this environment."
  value       = local.name_prefix
}

output "aws_account_id" {
  description = "AWS account the stack is deployed to."
  value       = data.aws_caller_identity.current.account_id
}

output "route53_zone_id" {
  description = "Route 53 hosted zone ID in use by this environment (created or supplied), or null if DNS is disabled."
  value       = local.route53_zone_id
}

output "route53_name_servers" {
  description = "Name servers (NS) for the Terraform-managed Route 53 hosted zone. Add these as NS records on the parent domain to delegate the subdomain."
  value       = var.hosted_zone_domain != null ? aws_route53_zone.delegated[0].name_servers : null
}
