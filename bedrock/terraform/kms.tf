# ─────────────────────────────────────────────────────────────────────────────
# Customer-managed key for invocation logs
#
# Second-order security point: the invocation log holds every prompt and every
# response in full. It is frequently more sensitive than the application that
# generated it — user PII, internal documents, and any secret someone pasted
# into a prompt all land here in plaintext. Giving it a dedicated CMK means
# access to that content is auditable in CloudTrail and revocable by editing one
# key policy, independently of who can read the bucket or the log group.
# ─────────────────────────────────────────────────────────────────────────────

data "aws_iam_policy_document" "logs_key" {
  count = local.kms_count

  # Without this the key is unmanageable: KMS has no implicit root access.
  statement {
    sid    = "EnableAccountAdmin"
    effect = "Allow"

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.account_id}:root"]
    }

    actions   = ["kms:*"]
    resources = ["*"]
  }

  # CloudWatch Logs encrypts with the key itself, not through the delivery role.
  statement {
    sid    = "AllowCloudWatchLogs"
    effect = "Allow"

    principals {
      type        = "Service"
      identifiers = ["logs.${local.region}.amazonaws.com"]
    }

    actions = [
      "kms:Encrypt",
      "kms:Decrypt",
      "kms:ReEncrypt*",
      "kms:GenerateDataKey*",
      "kms:DescribeKey",
    ]

    resources = ["*"]

    # Scopes the grant to log groups in this account, so the key cannot be used
    # to encrypt an unrelated log group elsewhere.
    condition {
      test     = "ArnLike"
      variable = "kms:EncryptionContext:aws:logs:arn"
      values   = ["arn:aws:logs:${local.region}:${local.account_id}:log-group:*"]
    }
  }

  # Bedrock writes objects into an SSE-KMS bucket and needs a data key to do it.
  statement {
    sid    = "AllowBedrockS3Delivery"
    effect = "Allow"

    principals {
      type        = "Service"
      identifiers = ["bedrock.amazonaws.com"]
    }

    actions = [
      "kms:Encrypt",
      "kms:GenerateDataKey*",
      "kms:DescribeKey",
    ]

    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_kms_key" "logs" {
  count = local.kms_count

  description             = "Encrypts Bedrock invocation logs for ${local.name}"
  enable_key_rotation     = true
  deletion_window_in_days = 7
  policy                  = data.aws_iam_policy_document.logs_key[0].json
  tags                    = local.tags
}

resource "aws_kms_alias" "logs" {
  count = local.kms_count

  name          = "alias/${local.name}-invocation-logs"
  target_key_id = aws_kms_key.logs[0].key_id
}
