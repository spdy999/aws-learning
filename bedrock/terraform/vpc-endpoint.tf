# ─────────────────────────────────────────────────────────────────────────────
# Private path to Bedrock via PrivateLink
#
# By default a call to bedrock-runtime leaves through an internet or NAT
# gateway and crosses the public internet to a public AWS endpoint. An
# interface endpoint places an ENI holding a private IP inside your subnet and
# resolves the service's DNS name to it, so the traffic never leaves the AWS
# network. Two consequences worth knowing:
#
#   * A private subnet needs no NAT gateway to reach Bedrock, which is both
#     cheaper and a smaller egress surface.
#   * The endpoint carries its own resource policy, giving a second enforcement
#     point independent of the caller's IAM policy. Both must allow the call.
# ─────────────────────────────────────────────────────────────────────────────

data "aws_availability_zones" "available" {
  count = local.vpce_count
  state = "available"
}

resource "aws_vpc" "bedrock" {
  count = local.vpce_count

  cidr_block = var.vpc_cidr

  # Both are required for private DNS on an interface endpoint. Without them
  # the service hostname keeps resolving to the public endpoint and traffic
  # quietly continues to take the internet path.
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.tags, { Name = "${local.name}-vpc" })
}

resource "aws_subnet" "private" {
  count = local.vpce_count > 0 ? length(var.private_subnet_cidrs) : 0

  vpc_id            = aws_vpc.bedrock[0].id
  cidr_block        = var.private_subnet_cidrs[count.index]
  availability_zone = data.aws_availability_zones.available[0].names[count.index]

  # No public IPs, no internet gateway, no NAT anywhere in this VPC. The
  # endpoint is the only way out, which is the point.
  map_public_ip_on_launch = false

  tags = merge(local.tags, { Name = "${local.name}-private-${count.index + 1}" })
}

resource "aws_security_group" "endpoint" {
  count = local.vpce_count

  name        = "${local.name}-bedrock-endpoint"
  description = "HTTPS from inside the VPC to the Bedrock interface endpoint"
  vpc_id      = aws_vpc.bedrock[0].id

  ingress {
    description = "HTTPS from within the VPC"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  # An interface endpoint ENI does not originate connections; it only answers
  # them. No egress rule is needed.

  tags = merge(local.tags, { Name = "${local.name}-bedrock-endpoint" })
}

# Endpoint policy — the second gate. Scoped to the same model and guardrail as
# the IAM policy, and to principals in this account, so a valid credential from
# another account cannot use this endpoint even if its own IAM policy allows it.
data "aws_iam_policy_document" "endpoint" {
  count = local.vpce_count

  statement {
    sid    = "AllowScopedBedrockAccess"
    effect = "Allow"

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    actions = concat(local.invoke_actions, ["bedrock:ApplyGuardrail"])

    resources = compact([
      local.model_arn,
      try(aws_bedrock_guardrail.this[0].guardrail_arn, ""),
    ])

    condition {
      test     = "StringEquals"
      variable = "aws:PrincipalAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_vpc_endpoint" "bedrock_runtime" {
  count = local.vpce_count

  vpc_id            = aws_vpc.bedrock[0].id
  service_name      = "com.amazonaws.${local.region}.bedrock-runtime"
  vpc_endpoint_type = "Interface"

  subnet_ids         = aws_subnet.private[*].id
  security_group_ids = [aws_security_group.endpoint[0].id]

  # Rewrites bedrock-runtime.<region>.amazonaws.com to the endpoint's private
  # IPs, so existing SDK code needs no change.
  private_dns_enabled = true

  policy = data.aws_iam_policy_document.endpoint[0].json

  tags = merge(local.tags, { Name = "${local.name}-bedrock-runtime" })
}

# Note: bedrock-runtime covers inference and ApplyGuardrail only. A full private
# deployment also needs endpoints for the control plane (com.amazonaws.<region>.bedrock)
# and, when agents or knowledge bases are in use, bedrock-agent-runtime.
