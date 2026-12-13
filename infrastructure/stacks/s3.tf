resource "aws_s3_bucket" "materials" {
  bucket = "${local.name_prefix}-materials-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket_public_access_block" "materials" {
  bucket = aws_s3_bucket.materials.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "materials" {
  bucket = aws_s3_bucket.materials.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "materials" {
  bucket = aws_s3_bucket.materials.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
    bucket_key_enabled = true
  }
}

data "aws_iam_policy_document" "materials_tls_only" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.materials.arn,
      "${aws_s3_bucket.materials.arn}/*",
    ]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "materials" {
  bucket     = aws_s3_bucket.materials.id
  policy     = data.aws_iam_policy_document.materials_tls_only.json
  depends_on = [aws_s3_bucket_public_access_block.materials]
}

resource "aws_s3_bucket_cors_configuration" "materials" {
  bucket = aws_s3_bucket.materials.id

  cors_rule {
    allowed_headers = ["*"]
    allowed_methods = ["PUT", "GET"]
    allowed_origins = concat(
      [local.public_url],
      var.environment == "dev" ? ["http://127.0.0.1:9292", "http://localhost:9292"] : []
    )
    expose_headers  = ["ETag"]
    max_age_seconds = 3600
  }
}
