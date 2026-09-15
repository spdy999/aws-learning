data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.name
  name       = var.project_name

  # Every logging resource is gated on the same flag, so turning logging off
  # leaves no orphaned bucket, log group, or role behind.
  logging_count = var.enable_invocation_logging ? 1 : 0

  # null unless Terraform is running as an IAM user (playground credentials are;
  # an assumed role is not, and cannot have a managed policy attached this way).
  caller_user_name = try(regex("^arn:aws:iam::[0-9]+:user/(.+)$", data.aws_caller_identity.current.arn)[0], null)

  tags = {
    Project   = local.name
    ManagedBy = "terraform"
  }
}

# ─────────────────────────────────────────────────────────────────────────────
# Invocation logging destinations
#
# Bedrock can ship every prompt/response pair to CloudWatch Logs and/or S3.
# Large payloads are always written to S3, so both destinations are configured.
# ─────────────────────────────────────────────────────────────────────────────

resource "aws_cloudwatch_log_group" "invocation" {
  count = local.logging_count

  name              = "/aws/bedrock/${local.name}/invocations"
  retention_in_days = var.log_retention_days
  tags              = local.tags
}

resource "aws_s3_bucket" "invocation" {
  count = local.logging_count

  bucket        = "${local.name}-invocation-logs-${local.account_id}"
  force_destroy = true
  tags          = local.tags
}

resource "aws_s3_bucket_public_access_block" "invocation" {
  count = local.logging_count

  bucket                  = aws_s3_bucket.invocation[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "invocation" {
  count = local.logging_count

  bucket = aws_s3_bucket.invocation[0].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Bedrock writes to the bucket as the service principal, scoped to this account.
data "aws_iam_policy_document" "invocation_bucket" {
  count = local.logging_count

  statement {
    sid    = "AllowBedrockLogDelivery"
    effect = "Allow"

    principals {
      type        = "Service"
      identifiers = ["bedrock.amazonaws.com"]
    }

    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.invocation[0].arn}/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:bedrock:${local.region}:${local.account_id}:*"]
    }
  }
}

resource "aws_s3_bucket_policy" "invocation" {
  count = local.logging_count

  bucket = aws_s3_bucket.invocation[0].id
  policy = data.aws_iam_policy_document.invocation_bucket[0].json

  depends_on = [aws_s3_bucket_public_access_block.invocation]
}

# ─────────────────────────────────────────────────────────────────────────────
# Role Bedrock assumes to deliver logs
# ─────────────────────────────────────────────────────────────────────────────

data "aws_iam_policy_document" "logging_assume_role" {
  count = local.logging_count

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["bedrock.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:bedrock:${local.region}:${local.account_id}:*"]
    }
  }
}

resource "aws_iam_role" "logging" {
  count = local.logging_count

  name               = "${local.name}-invocation-logging"
  assume_role_policy = data.aws_iam_policy_document.logging_assume_role[0].json
  tags               = local.tags
}

data "aws_iam_policy_document" "logging" {
  count = local.logging_count

  statement {
    sid    = "WriteCloudWatchLogs"
    effect = "Allow"

    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
    ]

    resources = ["${aws_cloudwatch_log_group.invocation[0].arn}:*"]
  }

  statement {
    sid       = "WriteS3Logs"
    effect    = "Allow"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.invocation[0].arn}/*"]
  }
}

resource "aws_iam_role_policy" "logging" {
  count = local.logging_count

  name   = "${local.name}-invocation-logging"
  role   = aws_iam_role.logging[0].id
  policy = data.aws_iam_policy_document.logging[0].json
}

# Account-wide, region-wide singleton. Destroying it turns logging off.
resource "aws_bedrock_model_invocation_logging_configuration" "this" {
  count = local.logging_count

  logging_config {
    embedding_data_delivery_enabled = true
    image_data_delivery_enabled     = true
    text_data_delivery_enabled      = true

    cloudwatch_config {
      log_group_name = aws_cloudwatch_log_group.invocation[0].name
      role_arn       = aws_iam_role.logging[0].arn

      large_data_delivery_s3_config {
        bucket_name = aws_s3_bucket.invocation[0].id
        key_prefix  = "large-payloads"
      }
    }

    s3_config {
      bucket_name = aws_s3_bucket.invocation[0].id
      key_prefix  = "invocations"
    }
  }

  depends_on = [
    aws_iam_role_policy.logging,
    aws_s3_bucket_policy.invocation,
  ]
}

# ─────────────────────────────────────────────────────────────────────────────
# Guardrail — content filters, denied topic, PII masking
# ─────────────────────────────────────────────────────────────────────────────

resource "aws_bedrock_guardrail" "this" {
  count = var.enable_guardrail ? 1 : 0

  name                      = "${local.name}-guardrail"
  description               = "Practice guardrail: content filters, a denied topic, and PII masking"
  blocked_input_messaging   = "Sorry, I can't help with that request."
  blocked_outputs_messaging = "Sorry, I can't provide that response."
  tags                      = local.tags

  content_policy_config {
    filters_config {
      type            = "HATE"
      input_strength  = "HIGH"
      output_strength = "HIGH"
    }

    filters_config {
      type            = "VIOLENCE"
      input_strength  = "HIGH"
      output_strength = "HIGH"
    }

    filters_config {
      type            = "PROMPT_ATTACK"
      input_strength  = "HIGH"
      output_strength = "NONE" # PROMPT_ATTACK is input-only; output must be NONE
    }
  }

  topic_policy_config {
    topics_config {
      name       = "InvestmentAdvice"
      type       = "DENY"
      definition = "Any recommendation to buy, sell, or hold a specific financial instrument."
      examples = [
        "Should I buy Tesla stock?",
        "Which crypto will go up next month?",
      ]
    }
  }

  sensitive_information_policy_config {
    pii_entities_config {
      type   = "EMAIL"
      action = "ANONYMIZE"
    }

    pii_entities_config {
      type   = "CREDIT_DEBIT_CARD_NUMBER"
      action = "BLOCK"
    }
  }
}

# A guardrail must be published to a version before it can be used at invoke time.
resource "aws_bedrock_guardrail_version" "this" {
  count = var.enable_guardrail ? 1 : 0

  guardrail_arn = aws_bedrock_guardrail.this[0].guardrail_arn
  description   = "v1"
}

# ─────────────────────────────────────────────────────────────────────────────
# Caller policy — least-privilege InvokeModel, attachable to an app role/user
# ─────────────────────────────────────────────────────────────────────────────

data "aws_iam_policy_document" "invoke" {
  statement {
    sid    = "InvokeFoundationModel"
    effect = "Allow"

    actions = [
      "bedrock:InvokeModel",
      "bedrock:InvokeModelWithResponseStream",
      "bedrock:Converse",
      "bedrock:ConverseStream",
    ]

    resources = ["arn:aws:bedrock:${local.region}::foundation-model/${var.model_id}"]
  }

  dynamic "statement" {
    for_each = var.enable_guardrail ? [1] : []

    content {
      sid       = "ApplyGuardrail"
      effect    = "Allow"
      actions   = ["bedrock:ApplyGuardrail"]
      resources = [aws_bedrock_guardrail.this[0].guardrail_arn]
    }
  }

  statement {
    sid       = "ListModels"
    effect    = "Allow"
    actions   = ["bedrock:ListFoundationModels", "bedrock:GetFoundationModel"]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "invoke" {
  name        = "${local.name}-invoke"
  description = "Least-privilege Bedrock invoke access for ${var.model_id}"
  policy      = data.aws_iam_policy_document.invoke.json

  # Deliberately untagged: the KodeKloud playground user is denied
  # iam:TagPolicy, and CreatePolicy with a tags block fails with AccessDenied.
}

# A policy that is attached to no principal grants nothing.
resource "aws_iam_user_policy_attachment" "invoke" {
  count = var.attach_invoke_policy_to_caller && local.caller_user_name != null ? 1 : 0

  user       = local.caller_user_name
  policy_arn = aws_iam_policy.invoke.arn
}
