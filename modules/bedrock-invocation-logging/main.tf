# ─────────────────────────────────────────────────────────────────────────────
# Bedrock model invocation logging
#
# Ships every prompt and response to CloudWatch Logs and S3. Both destinations
# are configured because payloads above the CloudWatch event size limit are
# only ever written to S3.
#
# The logging configuration itself is a singleton per account per region:
# applying it replaces whatever was there, and destroying it turns account-wide
# logging off rather than just removing your own.
# ─────────────────────────────────────────────────────────────────────────────

locals {
  use_kms = var.kms_key_arn != null
}

# ─── Log group ───────────────────────────────────────────────────────────────

resource "aws_cloudwatch_log_group" "this" {
  name              = "/aws/bedrock/${var.name}/invocations"
  retention_in_days = var.log_retention_days
  kms_key_id        = var.kms_key_arn
  tags              = var.tags
}

# ─── Delivery role ───────────────────────────────────────────────────────────

data "aws_iam_policy_document" "assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["bedrock.amazonaws.com"]
    }

    # Confused-deputy protection: without these, any account could induce
    # Bedrock to assume this role on its behalf.
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.account_id]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:bedrock:${var.region}:${var.account_id}:*"]
    }
  }
}

resource "aws_iam_role" "this" {
  name               = "${var.name}-invocation-logging"
  assume_role_policy = data.aws_iam_policy_document.assume_role.json
  tags               = var.tags
}

data "aws_iam_policy_document" "role" {
  statement {
    sid       = "WriteCloudWatchLogs"
    effect    = "Allow"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.this.arn}:*"]
  }

  statement {
    sid       = "WriteS3Logs"
    effect    = "Allow"
    actions   = ["s3:PutObject"]
    resources = ["${var.bucket_arn}/*"]
  }

  # SSE-KMS makes an object write need two permissions, not one: s3:PutObject
  # alone fails without the data key.
  dynamic "statement" {
    for_each = local.use_kms ? [1] : []

    content {
      sid       = "UseLogEncryptionKey"
      effect    = "Allow"
      actions   = ["kms:GenerateDataKey", "kms:Encrypt", "kms:DescribeKey"]
      resources = [var.kms_key_arn]
    }
  }
}

resource "aws_iam_role_policy" "this" {
  name   = "${var.name}-invocation-logging"
  role   = aws_iam_role.this.id
  policy = data.aws_iam_policy_document.role.json
}

# ─── The singleton ───────────────────────────────────────────────────────────

resource "aws_bedrock_model_invocation_logging_configuration" "this" {
  logging_config {
    embedding_data_delivery_enabled = true
    image_data_delivery_enabled     = true
    text_data_delivery_enabled      = true

    cloudwatch_config {
      log_group_name = aws_cloudwatch_log_group.this.name
      role_arn       = aws_iam_role.this.arn

      large_data_delivery_s3_config {
        bucket_name = var.bucket_name
        key_prefix  = var.large_data_key_prefix
      }
    }

    s3_config {
      bucket_name = var.bucket_name
      key_prefix  = var.s3_key_prefix
    }
  }

  # Bedrock validates the destinations when the configuration is created, so
  # the permissions have to exist first or the call is rejected.
  depends_on = [aws_iam_role_policy.this]
}
