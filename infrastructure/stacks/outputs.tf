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

output "public_url" {
  description = "Canonical HTTPS URL for the environment (custom domain if configured, otherwise API Gateway default URL)."
  value       = local.public_url
}

output "oauth_callback_url" {
  description = "OAuth 2.0 redirect URI to register in Google Cloud Console."
  value       = "${local.public_url}/api/oauth/callback"
}

output "lambda_function_name" {
  description = "Name of the environment's Lambda function."
  value       = aws_lambda_function.app.function_name
}

output "oauth_client_id_param" {
  description = "SSM Parameter Store name for the OAuth client ID."
  value       = aws_ssm_parameter.oauth_client_id.name
}

output "oauth_client_secret_param" {
  description = "SSM Parameter Store name for the OAuth client secret."
  value       = aws_ssm_parameter.oauth_client_secret.name
}

output "session_secret_param" {
  description = "SSM Parameter Store name for the session HMAC secret."
  value       = aws_ssm_parameter.session_secret.name
}
