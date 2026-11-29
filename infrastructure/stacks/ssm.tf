resource "aws_ssm_parameter" "oauth_client_id" {
  name        = local.oauth_client_id_param
  description = "OAuth client ID for ${local.name_prefix}"
  type        = "SecureString"
  value       = "REPLACE_ME"

  lifecycle {
    ignore_changes = [value]
  }
}

resource "aws_ssm_parameter" "oauth_client_secret" {
  name        = local.oauth_client_secret_param
  description = "OAuth client secret for ${local.name_prefix}"
  type        = "SecureString"
  value       = "REPLACE_ME"

  lifecycle {
    ignore_changes = [value]
  }
}

resource "aws_ssm_parameter" "session_secret" {
  name        = local.session_secret_param
  description = "Session HMAC secret for ${local.name_prefix}"
  type        = "SecureString"
  value       = "REPLACE_ME"

  lifecycle {
    ignore_changes = [value]
  }
}
