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

output "lambda_function_arn" {
  description = "ARN of the environment's Lambda function."
  value       = aws_lambda_function.app.arn
}

output "dynamodb_table_name" {
  description = "Name of the single-table DynamoDB table."
  value       = aws_dynamodb_table.app.name
}

output "dynamodb_table_arn" {
  description = "ARN of the single-table DynamoDB table."
  value       = aws_dynamodb_table.app.arn
}

output "materials_bucket_name" {
  description = "Name of the private S3 bucket for study materials and normalized bundles."
  value       = aws_s3_bucket.materials.bucket
}

output "materials_bucket_arn" {
  description = "ARN of the private S3 bucket for study materials and normalized bundles."
  value       = aws_s3_bucket.materials.arn
}

output "byok_kms_key_id" {
  description = "Key ID of the customer-managed KMS key for BYOK LLM API keys."
  value       = aws_kms_key.byok.key_id
}

output "byok_kms_key_arn" {
  description = "ARN of the customer-managed KMS key for BYOK LLM API keys."
  value       = aws_kms_key.byok.arn
}

output "byok_kms_key_alias" {
  description = "Alias of the customer-managed KMS key for BYOK LLM API keys."
  value       = aws_kms_alias.byok.name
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

output "gemini_api_key_param" {
  description = "SSM Parameter Store name for the shared operator Gemini API key."
  value       = aws_ssm_parameter.gemini_api_key.name
}

output "email_hmac_secret_param" {
  description = "SSM Parameter Store name for the email HMAC pepper."
  value       = aws_ssm_parameter.email_hmac_secret.name
}
