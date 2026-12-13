resource "aws_kms_key" "byok" {
  description              = "BYOK LLM API key encryption key for ${local.name_prefix}"
  key_usage                = "ENCRYPT_DECRYPT"
  customer_master_key_spec = "SYMMETRIC_DEFAULT"
  deletion_window_in_days  = 30
  enable_key_rotation      = true
}

resource "aws_kms_alias" "byok" {
  name          = "alias/${local.name_prefix}-byok"
  target_key_id = aws_kms_key.byok.key_id
}
