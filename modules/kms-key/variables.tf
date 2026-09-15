variable "name" {
  description = "Alias name, without the alias/ prefix"
  type        = string
}

variable "description" {
  description = "Key description"
  type        = string
  default     = "Managed by Terraform"
}

variable "account_id" {
  description = "Account granted key administration, and used to scope service trust"
  type        = string
}

variable "enable_key_rotation" {
  description = "Rotate the backing key material yearly"
  type        = bool
  default     = true
}

variable "deletion_window_in_days" {
  description = "Waiting period before a scheduled deletion takes effect, 7 to 30"
  type        = number
  default     = 7
}

variable "cloudwatch_logs_region" {
  description = <<-EOT
    Region whose CloudWatch Logs service may use the key. CloudWatch Logs
    encrypts through the key directly rather than through any delivery role, so
    it needs its own grant. null omits the grant entirely.
  EOT
  type        = string
  default     = null
}

variable "encrypting_service_principals" {
  description = <<-EOT
    Service principals allowed to generate data keys with this key, for example
    ["bedrock.amazonaws.com", "delivery.logs.amazonaws.com"]. Each grant is
    scoped by aws:SourceAccount, which is the confused-deputy guard: without it
    any account could induce the service to use your key on its behalf.
  EOT
  type        = list(string)
  default     = []
}

variable "key_user_arns" {
  description = "IAM principals allowed to encrypt and decrypt with the key"
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Tags applied to the key"
  type        = map(string)
  default     = {}
}
