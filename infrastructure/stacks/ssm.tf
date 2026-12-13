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

resource "aws_ssm_parameter" "gemini_api_key" {
  name        = local.gemini_api_key_param
  description = "Shared operator Gemini API key for ${local.name_prefix}"
  type        = "SecureString"
  value       = "REPLACE_ME"

  lifecycle {
    ignore_changes = [value]
  }
}

resource "aws_ssm_parameter" "email_hmac_secret" {
  name        = local.email_hmac_secret_param
  description = "HMAC-SHA256 pepper for allowlist and erasure lookups in ${local.name_prefix}"
  type        = "SecureString"
  value       = "REPLACE_ME"

  lifecycle {
    ignore_changes = [value]
  }
}
