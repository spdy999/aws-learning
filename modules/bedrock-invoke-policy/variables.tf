variable "name" {
  description = "Policy name, before any suffix"
  type        = string
}

variable "name_suffix" {
  description = <<-EOT
    Appended to the policy name. Some restricted accounts allow iam:CreatePolicy
    but deny iam:CreatePolicyVersion and iam:DeletePolicy, making policies
    create-only; bumping this suffix is then the only way to iterate.
  EOT
  type        = string
  default     = ""
}

variable "model_arn" {
  description = "Foundation model ARN the policy permits. Note these carry no account ID."
  type        = string
}

variable "description" {
  description = "Policy description. Changing it forces replacement of the policy."
  type        = string
  default     = "Least-privilege Bedrock invoke access"
}

variable "invoke_actions" {
  description = "Bedrock actions treated as model invocation"
  type        = list(string)
  default = [
    "bedrock:InvokeModel",
    "bedrock:InvokeModelWithResponseStream",
    "bedrock:Converse",
    "bedrock:ConverseStream",
  ]
}

variable "allowed_regions" {
  description = <<-EOT
    Regions permitted via the aws:RequestedRegion global condition key. This is
    the data-residency control: the credential cannot reach Bedrock elsewhere
    regardless of SDK configuration.
  EOT
  type        = list(string)
}

variable "guardrail_arn" {
  description = "Guardrail the policy allows ApplyGuardrail against. null to omit."
  type        = string
  default     = null
}

variable "guardrail_condition_value" {
  description = <<-EOT
    Value for the bedrock:GuardrailIdentifier condition, normally "<arn>:<version>".
    null leaves the condition off, allowing unguarded calls.
  EOT
  type        = string
  default     = null
}

variable "deny_cross_region_inference" {
  description = "Add an explicit Deny on inference profile ARNs"
  type        = bool
  default     = true
}

variable "source_vpce" {
  description = "VPC endpoint id required via aws:SourceVpce. null to omit."
  type        = string
  default     = null
}

variable "attach_to_user" {
  description = "IAM user name to attach the policy to. null to skip; a policy attached to nobody grants nothing."
  type        = string
  default     = null
}

variable "tags" {
  description = "Tags for the policy. Leave empty where iam:TagPolicy is denied."
  type        = map(string)
  default     = {}
}
