# Customer-managed KMS key with a composed key policy.
#
# A CMK rather than an AWS-managed key buys three things: the key policy is
# yours to audit and revoke, usage shows up in CloudTrail against a key you
# named, and access can be withdrawn independently of who can read the resource
# the key protects. That last point matters most for logs — an invocation or
# access log often holds more sensitive content than the workload that wrote it.

data "aws_iam_policy_document" "this" {
  # KMS grants no implicit root access. Without this statement the key is
  # unmanageable, and unlike most AWS resources there is no way to recover it.
  statement {
    sid    = "EnableAccountAdmin"
    effect = "Allow"

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${var.account_id}:root"]
    }

    actions   = ["kms:*"]
    resources = ["*"]
  }

  dynamic "statement" {
    for_each = var.cloudwatch_logs_region != null ? [var.cloudwatch_logs_region] : []

    content {
      sid    = "AllowCloudWatchLogs"
      effect = "Allow"

      principals {
        type        = "Service"
        identifiers = ["logs.${statement.value}.amazonaws.com"]
      }

      actions = [
        "kms:Encrypt",
        "kms:Decrypt",
        "kms:ReEncrypt*",
        "kms:GenerateDataKey*",
        "kms:DescribeKey",
      ]

      resources = ["*"]

      # Confines the grant to log groups in this account, so the key cannot be
      # used to encrypt an unrelated log group elsewhere.
      condition {
        test     = "ArnLike"
        variable = "kms:EncryptionContext:aws:logs:arn"
        values   = ["arn:aws:logs:${statement.value}:${var.account_id}:log-group:*"]
      }
    }
  }

  dynamic "statement" {
    for_each = toset(var.encrypting_service_principals)

    content {
      sid    = "Allow${replace(title(replace(statement.value, ".", " ")), " ", "")}"
      effect = "Allow"

      principals {
        type        = "Service"
        identifiers = [statement.value]
      }

      actions   = ["kms:Encrypt", "kms:GenerateDataKey*", "kms:DescribeKey"]
      resources = ["*"]

      condition {
        test     = "StringEquals"
        variable = "aws:SourceAccount"
        values   = [var.account_id]
      }
    }
  }

  dynamic "statement" {
    for_each = length(var.key_user_arns) > 0 ? [1] : []

    content {
      sid    = "AllowKeyUsers"
      effect = "Allow"

      principals {
        type        = "AWS"
        identifiers = var.key_user_arns
      }

      actions = [
        "kms:Encrypt",
        "kms:Decrypt",
        "kms:ReEncrypt*",
        "kms:GenerateDataKey*",
        "kms:DescribeKey",
      ]

      resources = ["*"]
    }
  }
}

resource "aws_kms_key" "this" {
  description             = var.description
  enable_key_rotation     = var.enable_key_rotation
  deletion_window_in_days = var.deletion_window_in_days
  policy                  = data.aws_iam_policy_document.this.json
  tags                    = var.tags
}

resource "aws_kms_alias" "this" {
  name          = "alias/${var.name}"
  target_key_id = aws_kms_key.this.key_id
}
