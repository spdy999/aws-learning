# ─────────────────────────────────────────────────────────────────────────────
# Interface endpoint (AWS PrivateLink) for any interface-type AWS service.
#
# By default a call to an AWS API leaves through an internet or NAT gateway and
# crosses the public internet to a public endpoint. An interface endpoint puts
# an ENI holding a private IP inside your subnet and resolves the service
# hostname to it, so the traffic never leaves the AWS network.
#
# Two consequences worth knowing:
#   * A private subnet needs no NAT gateway to reach the service, which is both
#     cheaper and a smaller egress surface.
#   * The endpoint carries its own resource policy — a second enforcement point
#     independent of the caller's IAM policy. Both must allow the call.
# ─────────────────────────────────────────────────────────────────────────────

locals {
  create_sg          = length(var.security_group_ids) == 0
  security_group_ids = local.create_sg ? [aws_security_group.this[0].id] : var.security_group_ids
}

resource "aws_security_group" "this" {
  count = local.create_sg ? 1 : 0

  name        = "${var.name}-endpoint"
  description = "HTTPS to the ${var.service_name} interface endpoint"
  vpc_id      = var.vpc_id

  ingress {
    description = "HTTPS from allowed CIDRs"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = var.allowed_cidr_blocks
  }

  # An endpoint ENI answers connections, it never originates them, so no egress
  # rule is required.

  tags = merge(var.tags, { Name = "${var.name}-endpoint" })
}

resource "aws_vpc_endpoint" "this" {
  vpc_id            = var.vpc_id
  service_name      = var.service_name
  vpc_endpoint_type = "Interface"

  subnet_ids          = var.subnet_ids
  security_group_ids  = local.security_group_ids
  private_dns_enabled = var.private_dns_enabled
  policy              = var.policy_json

  tags = merge(var.tags, { Name = var.name })
}
