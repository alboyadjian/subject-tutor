output "name_prefix" {
  description = "Prefix for resource names in this environment."
  value       = local.name_prefix
}

output "aws_account_id" {
  description = "AWS account the stack is deployed to."
  value       = data.aws_caller_identity.current.account_id
}
