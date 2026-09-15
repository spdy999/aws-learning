variable "aws_region" {
  description = "AWS region. Bedrock model availability differs per region; us-east-1 has the widest selection."
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Name prefix applied to every resource in this module"
  type        = string
  default     = "bedrock-lab"
}

variable "model_id" {
  description = <<-EOT
    Foundation model the sample app invokes. Model access must be granted first in the
    Bedrock console (Model access page) — Terraform cannot enable it.
    Examples: amazon.nova-lite-v1:0, amazon.titan-text-express-v1,
              anthropic.claude-3-5-sonnet-20240620-v1:0
  EOT
  type        = string
  default     = "amazon.nova-lite-v1:0"
}

variable "enable_invocation_logging" {
  description = "Create the account-wide Bedrock model invocation logging configuration. Only one such configuration may exist per account per region."
  type        = bool
  default     = true
}

variable "enable_guardrail" {
  description = "Create a Bedrock Guardrail plus a published version"
  type        = bool
  default     = true
}

variable "attach_invoke_policy_to_caller" {
  description = <<-EOT
    Attach the invoke policy to the IAM user Terraform is running as. Creating
    the policy alone grants nothing — an unattached policy is inert, and calls
    fail with "no identity-based policy allows the bedrock:InvokeModel action".
    Has no effect when the caller is a role rather than a user.

    Defaults to false because the KodeKloud playground blocks iam:AttachUserPolicy
    with an organization SCP. Attach the policy from an account that can, or run
    this against your own AWS account.
  EOT
  type        = bool
  default     = false
}

variable "log_retention_days" {
  description = "CloudWatch Logs retention for Bedrock invocation logs"
  type        = number
  default     = 7
}

variable "tag_iam_policy" {
  description = <<-EOT
    Tag the invoke policy. The KodeKloud playground denies iam:TagPolicy, and
    CreatePolicy fails when a tags block is present, so this is off by default.
  EOT
  type        = bool
  default     = false
}

variable "policy_name_suffix" {
  description = <<-EOT
    Appended to the invoke policy name. The KodeKloud playground allows
    iam:CreatePolicy but denies iam:CreatePolicyVersion and iam:DeletePolicy,
    so an existing policy can be neither updated nor replaced in place. Bumping
    this suffix creates a new policy alongside the old one, which is the only
    way to iterate on policy content there. Leave empty in a normal account.
  EOT
  type        = string
  default     = ""
}

# ─── Policy conditions ───────────────────────────────────────────────────────

variable "allowed_regions" {
  description = <<-EOT
    Regions the invoke policy permits, enforced with the aws:RequestedRegion
    global condition key. This is the data-residency control: set it to
    ["eu-central-1"] and the credential cannot call Bedrock anywhere else, no
    matter how the SDK is configured. Empty list means "pin to aws_region".
  EOT
  type        = list(string)
  default     = []
}

variable "require_guardrail_on_invoke" {
  description = <<-EOT
    Require every model call to carry this guardrail, using the
    bedrock:GuardrailIdentifier condition key. The key is only present on the
    request when the caller passes guardrailConfig, so an unguarded call fails
    to match the Allow statement and is denied. Has no effect when
    enable_guardrail is false.
  EOT
  type        = bool
  default     = true
}

variable "deny_cross_region_inference" {
  description = <<-EOT
    Add an explicit Deny on inference profile ARNs. Cross-region inference
    profiles transparently route inference to other regions for capacity, which
    silently breaks data residency. Denying them is the conservative default for
    a residency-constrained workload.
  EOT
  type        = bool
  default     = true
}

# ─── Private networking ──────────────────────────────────────────────────────

variable "enable_vpc_endpoint" {
  description = <<-EOT
    Create a VPC with an interface endpoint for bedrock-runtime, so calls reach
    Bedrock over PrivateLink instead of the public internet. Costs roughly
    USD 7 per month per AZ, so it is off by default.
  EOT
  type        = bool
  default     = false
}

variable "require_vpc_endpoint_on_invoke" {
  description = <<-EOT
    Add an aws:SourceVpce condition to the invoke policy so the credential only
    works through the interface endpoint. Leaked keys then fail from the open
    internet. Requires enable_vpc_endpoint.
  EOT
  type        = bool
  default     = false
}

variable "vpc_cidr" {
  description = "CIDR for the VPC that hosts the interface endpoint"
  type        = string
  default     = "10.20.0.0/16"
}

variable "private_subnet_cidrs" {
  description = "Private subnet CIDRs, one per AZ, that hold the endpoint's network interfaces"
  type        = list(string)
  default     = ["10.20.1.0/24", "10.20.2.0/24"]
}

# ─── Encryption ──────────────────────────────────────────────────────────────

variable "enable_customer_managed_key" {
  description = <<-EOT
    Encrypt the invocation logs with a customer-managed KMS key rather than an
    AWS-managed one. Invocation logs hold full prompts and responses, so they
    are usually more sensitive than the workload that produced them — a CMK is
    what lets you audit and revoke access to that content independently.
    Only relevant when enable_invocation_logging is true. Costs USD 1 per month.
  EOT
  type        = bool
  default     = true
}
