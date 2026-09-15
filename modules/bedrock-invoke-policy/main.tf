data "aws_iam_policy_document" "this" {
  statement {
    sid       = "InvokeFoundationModel"
    effect    = "Allow"
    actions   = var.invoke_actions
    resources = [var.model_arn]

    # Data residency, enforced on the credential rather than trusted to the SDK.
    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = var.allowed_regions
    }

    # Forces every call to carry the guardrail. The key only appears on the
    # request when the caller passes guardrailConfig, and StringEquals against
    # an absent key evaluates false — so an unguarded call fails to match this
    # Allow and falls through to the implicit deny. That is the enforcement;
    # no separate Deny statement is required.
    dynamic "condition" {
      for_each = var.guardrail_condition_value != null ? [1] : []

      content {
        test     = "StringEquals"
        variable = "bedrock:GuardrailIdentifier"
        values   = [var.guardrail_condition_value]
      }
    }

    # Confines the credential to the private path. A key leaked outside the VPC
    # is then unusable.
    dynamic "condition" {
      for_each = var.source_vpce != null ? [1] : []

      content {
        test     = "StringEquals"
        variable = "aws:SourceVpce"
        values   = [var.source_vpce]
      }
    }
  }

  # Cross-region inference profiles transparently route inference to other
  # regions for capacity, which quietly breaks data residency.
  #
  # The Allow above already fails to cover them, but not for the reason most
  # people expect: an inference profile is a different resource type with a
  # different ARN shape, carrying an account ID where a foundation model has
  # none.
  #
  #   arn:aws:bedrock:us-east-1::foundation-model/amazon.nova-lite-v1:0
  #   arn:aws:bedrock:us-east-1:123456789012:inference-profile/us.amazon.nova-lite-v1:0
  #
  # So a model-scoped Allow never matches a profile call. This explicit Deny
  # states the intent, and survives someone later widening the Allow.
  dynamic "statement" {
    for_each = var.deny_cross_region_inference ? [1] : []

    content {
      sid     = "DenyCrossRegionInferenceProfiles"
      effect  = "Deny"
      actions = var.invoke_actions
      resources = [
        "arn:aws:bedrock:*:*:inference-profile/*",
        "arn:aws:bedrock:*:*:application-inference-profile/*",
      ]
    }
  }

  dynamic "statement" {
    for_each = var.guardrail_arn != null ? [1] : []

    content {
      sid       = "ApplyGuardrail"
      effect    = "Allow"
      actions   = ["bedrock:ApplyGuardrail"]
      resources = [var.guardrail_arn]
    }
  }

  statement {
    sid       = "ListModels"
    effect    = "Allow"
    actions   = ["bedrock:ListFoundationModels", "bedrock:GetFoundationModel"]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "this" {
  name = "${var.name}${var.name_suffix}"

  # Changing an IAM policy description forces replacement, so this is worth
  # getting right once: keep it stable, and pass a label rather than deriving
  # it from an ARN that may change shape.
  description = var.description
  policy      = data.aws_iam_policy_document.this.json
  tags        = var.tags
}

resource "aws_iam_user_policy_attachment" "this" {
  count = var.attach_to_user != null ? 1 : 0

  user       = var.attach_to_user
  policy_arn = aws_iam_policy.this.arn
}
