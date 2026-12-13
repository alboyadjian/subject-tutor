data "archive_file" "placeholder" {
  type        = "zip"
  output_path = "${path.module}/.terraform-build/placeholder.zip"

  source {
    content  = file("${path.module}/lambda/placeholder_handler.rb")
    filename = "lambda_handler.rb"
  }
}

resource "aws_cloudwatch_log_group" "lambda" {
  name              = "/aws/lambda/${local.name_prefix}"
  retention_in_days = var.log_retention_days
}

resource "aws_lambda_function" "app" {
  function_name = local.name_prefix
  role          = aws_iam_role.lambda.arn
  handler       = "lambda_handler.Placeholder.process"
  runtime       = "ruby3.4"
  description   = "Subject Tutor (${var.environment})"

  filename         = data.archive_file.placeholder.output_path
  source_code_hash = data.archive_file.placeholder.output_base64sha256

  timeout       = var.lambda_timeout
  memory_size   = var.memory_size
  architectures = ["arm64"]

  environment {
    variables = {
      PUBLIC_URL                = local.public_url
      APP_TABLE                 = aws_dynamodb_table.app.name
      MATERIALS_BUCKET          = aws_s3_bucket.materials.bucket
      BYOK_KMS_KEY_ID           = aws_kms_alias.byok.name
      OAUTH_CLIENT_ID_PARAM     = aws_ssm_parameter.oauth_client_id.name
      OAUTH_CLIENT_SECRET_PARAM = aws_ssm_parameter.oauth_client_secret.name
      SESSION_SECRET_PARAM      = aws_ssm_parameter.session_secret.name
      GEMINI_API_KEY_PARAM      = aws_ssm_parameter.gemini_api_key.name
      EMAIL_HMAC_SECRET_PARAM   = aws_ssm_parameter.email_hmac_secret.name
      OAUTH_AUTHORIZE_URL       = var.oauth_authorize_url
      OAUTH_TOKEN_URL           = var.oauth_token_url
      OAUTH_USERINFO_URL        = var.oauth_userinfo_url
      OAUTH_SCOPES              = var.oauth_scopes
      JOBS_RUNNER               = "lambda_self"
      RACK_ENV                  = "production"
      BUNDLE_WITHOUT            = "development:test"
      APP_VERSION               = "oauth-probe"
    }
  }

  depends_on = [aws_cloudwatch_log_group.lambda]

  lifecycle {
    ignore_changes = [
      filename,
      source_code_hash,
      s3_bucket,
      s3_key,
      image_uri,
      handler,
      environment[0].variables["APP_VERSION"],
    ]
  }
}
