variable "name" {
  description = "Guardrail name"
  type        = string
}

variable "description" {
  description = "Guardrail description"
  type        = string
  default     = "Managed by Terraform"
}

variable "blocked_input_messaging" {
  description = "Returned to the caller when an input is blocked"
  type        = string
  default     = "Sorry, I can't help with that request."
}

variable "blocked_outputs_messaging" {
  description = "Returned to the caller when a model response is blocked"
  type        = string
  default     = "Sorry, I can't provide that response."
}

variable "content_filters" {
  description = <<-EOT
    Managed content categories. Strengths are NONE, LOW, MEDIUM, or HIGH.
    PROMPT_ATTACK is evaluated on the input side only, so its output_strength
    must be NONE — anything else is rejected by the API.
  EOT
  type = list(object({
    type            = string
    input_strength  = string
    output_strength = string
  }))
  default = []
}

variable "denied_topics" {
  description = <<-EOT
    Topics to refuse, each described in plain English. The model classifies
    against the definition, so no keyword list or fine-tuning is involved.
  EOT
  type = list(object({
    name       = string
    definition = string
    examples   = list(string)
  }))
  default = []
}

variable "pii_entities" {
  description = <<-EOT
    Built-in PII entity types and what to do with each: BLOCK refuses the whole
    exchange, ANONYMIZE rewrites just the matched span.
  EOT
  type = list(object({
    type   = string
    action = string
  }))
  default = []
}

variable "version_description" {
  description = "Description recorded on the published guardrail version"
  type        = string
  default     = "v1"
}

variable "tags" {
  description = "Tags applied to the guardrail"
  type        = map(string)
  default     = {}
}
