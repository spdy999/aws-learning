variable "name" {
  description = "Name prefix for the log group, bucket, role, and key"
  type        = string
}

variable "account_id" {
  description = "Account that owns the destinations, used to scope service trust"
  type        = string
}

variable "region" {
  description = "Region the logging configuration applies to"
  type        = string
}

variable "log_retention_days" {
  description = "CloudWatch Logs retention"
  type        = number
  default     = 7
}

variable "kms_key_arn" {
  description = <<-EOT
    Key encrypting the log group and the bucket. Invocation logs hold every
    prompt and response in full, so they are often more sensitive than the
    workload that produced them; a dedicated key makes access to that content
    auditable and revocable on its own. null falls back to AES256 on the bucket
    and an AWS-managed key on the log group.
  EOT
  type        = string
  default     = null
}

variable "s3_key_prefix" {
  description = "Prefix for invocation records in the bucket"
  type        = string
  default     = "invocations"
}

variable "large_data_key_prefix" {
  description = "Prefix for payloads too large for CloudWatch Logs"
  type        = string
  default     = "large-payloads"
}

variable "tags" {
  description = "Tags applied to every resource in the module"
  type        = map(string)
  default     = {}
}

variable "bucket_name" {
  description = "Bucket receiving invocation records and oversized payloads. Create it with modules/s3-bucket."
  type        = string
}

variable "bucket_arn" {
  description = "ARN of that bucket, used to scope the delivery role"
  type        = string
}
