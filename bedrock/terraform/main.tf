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

  kms_count  = var.enable_invocation_logging && var.enable_customer_managed_key ? 1 : 0
  vpce_count = var.enable_vpc_endpoint ? 1 : 0

  invoke_actions = [
    "bedrock:InvokeModel",
    "bedrock:InvokeModelWithResponseStream",
    "bedrock:Converse",
    "bedrock:ConverseStream",
  ]

  model_arn = "arn:aws:bedrock:${local.region}::foundation-model/${var.model_id}"

  allowed_regions = length(var.allowed_regions) > 0 ? var.allowed_regions : [var.aws_region]

  require_guardrail = var.enable_guardrail && var.require_guardrail_on_invoke
  require_vpce      = var.enable_vpc_endpoint && var.require_vpc_endpoint_on_invoke

  # Appending ":<version>" pins callers to the published version, so editing the
  # Draft cannot change what production is allowed to use.
  guardrail_condition_value = var.enable_guardrail ? "${aws_bedrock_guardrail.this[0].guardrail_arn}:${aws_bedrock_guardrail_version.this[0].version}" : ""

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
  kms_key_id        = try(aws_kms_key.logs[0].arn, null)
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
      sse_algorithm     = local.kms_count > 0 ? "aws:kms" : "AES256"
      kms_master_key_id = try(aws_kms_key.logs[0].arn, null)
    }

    # Cuts KMS calls, and the cost of them, by reusing one data key per prefix
    # instead of requesting one per object.
    bucket_key_enabled = local.kms_count > 0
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

  # SSE-KMS makes the object write a two-permission operation: s3:PutObject is
  # not enough without the data key.
  dynamic "statement" {
    for_each = local.kms_count > 0 ? [1] : []

    content {
      sid       = "UseLogEncryptionKey"
      effect    = "Allow"
      actions   = ["kms:GenerateDataKey", "kms:Encrypt", "kms:DescribeKey"]
      resources = [aws_kms_key.logs[0].arn]
    }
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

    actions = local.invoke_actions

    resources = ["arn:aws:bedrock:${local.region}::foundation-model/${var.model_id}"]

    # Data residency. Pins the call to an approved region regardless of what
    # the SDK is configured with. aws:RequestedRegion is a global condition
    # key, so the same clause works for any AWS service.
    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = local.allowed_regions
    }

    # Forces every invoke to carry a guardrail. The key is only present on the
    # request when the caller passes guardrailConfig, and StringEquals against
    # an absent key evaluates false — so an unguarded call fails to match this
    # Allow and falls through to an implicit deny. That is the enforcement.
    dynamic "condition" {
      for_each = local.require_guardrail ? [1] : []

      content {
        test     = "StringEquals"
        variable = "bedrock:GuardrailIdentifier"
        values   = [local.guardrail_condition_value]
      }
    }

    # Confines the call to the private path through the VPC interface endpoint.
    dynamic "condition" {
      for_each = local.require_vpce ? [1] : []

      content {
        test     = "StringEquals"
        variable = "aws:SourceVpce"
        values   = [aws_vpc_endpoint.bedrock_runtime[0].id]
      }
    }
  }

  # Cross-region inference profiles are the quiet way to break data residency:
  # they transparently route inference to other regions for capacity. The Allow
  # above does not cover them, but not for the reason most people assume —
  # an inference profile is a *different resource type* with a different ARN
  # shape, carrying an account ID where a foundation model has none:
  #
  #   arn:aws:bedrock:us-east-1::foundation-model/amazon.nova-lite-v1:0
  #   arn:aws:bedrock:us-east-1:123456789012:inference-profile/us.amazon.nova-lite-v1:0
  #
  # So a carefully model-scoped Allow simply fails to match, and a caller who
  # switches to a "us." profile gets denied by omission. This explicit Deny
  # makes the intent legible rather than accidental, and survives someone later
  # widening the Allow to a wildcard resource.
  dynamic "statement" {
    for_each = var.deny_cross_region_inference ? [1] : []

    content {
      sid     = "DenyCrossRegionInferenceProfiles"
      effect  = "Deny"
      actions = local.invoke_actions
      resources = [
        "arn:aws:bedrock:*:*:inference-profile/*",
        "arn:aws:bedrock:*:*:application-inference-profile/*",
      ]
    }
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
  name        = "${local.name}-invoke${var.policy_name_suffix}"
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
