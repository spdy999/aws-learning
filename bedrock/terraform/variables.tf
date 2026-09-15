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
