data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.name
  name       = var.project_name

  # Foundation model ARNs carry no account id — the model is AWS's resource,
  # not yours. Inference profile ARNs do, which is why a model-scoped policy
  # never matches a profile call. See modules/bedrock-invoke-policy.
  model_arn = "arn:aws:bedrock:${local.region}::foundation-model/${var.model_id}"

  allowed_regions = length(var.allowed_regions) > 0 ? var.allowed_regions : [var.aws_region]

  # null unless Terraform runs as an IAM user. An assumed role cannot take a
  # managed policy attachment this way.
  caller_user_name = try(regex("^arn:aws:iam::[0-9]+:user/(.+)$", data.aws_caller_identity.current.arn)[0], null)
  attach_to_user   = var.attach_invoke_policy_to_caller ? local.caller_user_name : null

  tags = {
    Project   = local.name
    ManagedBy = "terraform"
  }
}

# ─── Bedrock-specific ────────────────────────────────────────────────────────

module "guardrail" {
  source = "../../modules/bedrock-guardrail"
  count  = var.enable_guardrail ? 1 : 0

  name        = "${local.name}-guardrail"
  description = "Practice guardrail: content filters, a denied topic, and PII masking"
  tags        = local.tags

  content_filters = [
    { type = "HATE", input_strength = "HIGH", output_strength = "HIGH" },
    { type = "VIOLENCE", input_strength = "HIGH", output_strength = "HIGH" },
    # PROMPT_ATTACK is evaluated on input only; output_strength must be NONE.
    { type = "PROMPT_ATTACK", input_strength = "HIGH", output_strength = "NONE" },
  ]

  denied_topics = [
    {
      name       = "InvestmentAdvice"
      definition = "Any recommendation to buy, sell, or hold a specific financial instrument."
      examples = [
        "Should I buy Tesla stock?",
        "Which crypto will go up next month?",
      ]
    },
  ]

  pii_entities = [
    { type = "EMAIL", action = "ANONYMIZE" },
    { type = "CREDIT_DEBIT_CARD_NUMBER", action = "BLOCK" },
  ]
}

module "invoke_policy" {
  source = "../../modules/bedrock-invoke-policy"

  name        = "${local.name}-invoke"
  name_suffix = var.policy_name_suffix
  model_arn   = local.model_arn
  description = "Least-privilege Bedrock invoke access for ${var.model_id}"

  allowed_regions             = local.allowed_regions
  deny_cross_region_inference = var.deny_cross_region_inference
  attach_to_user              = local.attach_to_user
  guardrail_arn               = try(module.guardrail[0].guardrail_arn, null)

  guardrail_condition_value = (
    var.enable_guardrail && var.require_guardrail_on_invoke
    ? module.guardrail[0].condition_value
    : null
  )

  source_vpce = (
    var.enable_vpc_endpoint && var.require_vpc_endpoint_on_invoke
    ? module.bedrock_endpoint[0].endpoint_id
    : null
  )

  # Untagged by default: some accounts deny iam:TagPolicy, and CreatePolicy
  # then fails outright when a tags block is present.
  tags = var.tag_iam_policy ? local.tags : {}
}

# Bedrock writes log objects as the service principal. The source conditions
# are confused-deputy protection: without them, any account could induce
# Bedrock to write into this bucket on its behalf.
data "aws_iam_policy_document" "log_bucket" {
  count = var.enable_invocation_logging ? 1 : 0

  statement {
    sid    = "AllowBedrockLogDelivery"
    effect = "Allow"

    principals {
      type        = "Service"
      identifiers = ["bedrock.amazonaws.com"]
    }

    actions   = ["s3:PutObject"]
    resources = ["arn:aws:s3:::${local.name}-invocation-logs-${local.account_id}/*"]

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

module "log_bucket" {
  source = "../../modules/s3-bucket"
  count  = var.enable_invocation_logging ? 1 : 0

  name            = "${local.name}-invocation-logs-${local.account_id}"
  force_destroy   = true
  kms_key_arn     = try(module.log_key[0].key_arn, null)
  expiration_days = var.log_retention_days
  policy_json     = data.aws_iam_policy_document.log_bucket[0].json
  tags            = local.tags
}

module "invocation_logging" {
  source = "../../modules/bedrock-invocation-logging"
  count  = var.enable_invocation_logging ? 1 : 0

  name               = local.name
  account_id         = local.account_id
  region             = local.region
  log_retention_days = var.log_retention_days
  kms_key_arn        = try(module.log_key[0].key_arn, null)
  bucket_name        = module.log_bucket[0].bucket_name
  bucket_arn         = module.log_bucket[0].bucket_arn
  tags               = local.tags

  # Bedrock validates the destinations when the configuration is created, so
  # the bucket policy has to be in place before the call is made.
  depends_on = [module.log_bucket]
}

# ─── Reusable building blocks ────────────────────────────────────────────────

module "log_key" {
  source = "../../modules/kms-key"
  count  = var.enable_invocation_logging && var.enable_customer_managed_key ? 1 : 0

  name        = "${local.name}-invocation-logs"
  description = "Encrypts Bedrock invocation logs for ${local.name}"
  account_id  = local.account_id
  tags        = local.tags

  cloudwatch_logs_region        = local.region
  encrypting_service_principals = ["bedrock.amazonaws.com"]
}

module "network" {
  source = "../../modules/vpc"
  count  = var.enable_vpc_endpoint ? 1 : 0

  name                 = local.name
  cidr_block           = var.vpc_cidr
  private_subnet_cidrs = var.private_subnet_cidrs
  tags                 = local.tags
}

# Endpoint policy — the second gate. Scoped to the same resources as the IAM
# policy and to principals in this account, so a valid credential from another
# account cannot use this endpoint even when its own IAM policy allows the call.
data "aws_iam_policy_document" "endpoint" {
  count = var.enable_vpc_endpoint ? 1 : 0

  statement {
    sid    = "AllowScopedBedrockAccess"
    effect = "Allow"

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    actions = [
      "bedrock:InvokeModel",
      "bedrock:InvokeModelWithResponseStream",
      "bedrock:Converse",
      "bedrock:ConverseStream",
      "bedrock:ApplyGuardrail",
    ]

    resources = compact([
      local.model_arn,
      try(module.guardrail[0].guardrail_arn, ""),
    ])

    condition {
      test     = "StringEquals"
      variable = "aws:PrincipalAccount"
      values   = [local.account_id]
    }
  }
}

module "bedrock_endpoint" {
  source = "../../modules/vpc-interface-endpoint"
  count  = var.enable_vpc_endpoint ? 1 : 0

  name         = "${local.name}-bedrock-runtime"
  service_name = "com.amazonaws.${local.region}.bedrock-runtime"

  vpc_id              = module.network[0].vpc_id
  subnet_ids          = module.network[0].private_subnet_ids
  allowed_cidr_blocks = [var.vpc_cidr]
  policy_json         = data.aws_iam_policy_document.endpoint[0].json
  tags                = local.tags
}

# Note: bedrock-runtime covers inference and ApplyGuardrail only. A fully
# private deployment also needs an endpoint for the control plane
# (com.amazonaws.<region>.bedrock) and, where agents or knowledge bases are in
# use, bedrock-agent-runtime. Both are the same module with a different
# service_name.
