variable "name" {
  description = "Bucket name. Globally unique across all of AWS, so suffix it with the account id."
  type        = string
}

variable "force_destroy" {
  description = <<-EOT
    Allow terraform destroy to delete a bucket that still holds objects.
    Convenient for labs and log buckets, dangerous for anything you care about.
  EOT
  type        = bool
  default     = false
}

variable "kms_key_arn" {
  description = <<-EOT
    Customer-managed key for default encryption. null falls back to AES256
    (SSE-S3), which is free and still encrypts at rest, but is not auditable or
    revocable per-key the way a CMK is.
  EOT
  type        = string
  default     = null
}

variable "bucket_key_enabled" {
  description = <<-EOT
    Reuse one data key per prefix instead of requesting one per object. Cuts
    KMS call volume and cost substantially on write-heavy buckets. Ignored
    without a CMK.
  EOT
  type        = bool
  default     = true
}

variable "block_public_access" {
  description = "Apply all four public access blocks. Leave on unless serving a public website."
  type        = bool
  default     = true
}

variable "versioning_enabled" {
  description = "Keep previous object versions"
  type        = bool
  default     = false
}

variable "policy_json" {
  description = "Bucket policy document. null leaves the bucket without one."
  type        = string
  default     = null
}

variable "expiration_days" {
  description = <<-EOT
    Delete objects this many days after creation. null disables the rule.
    Worth setting on log buckets: retention you never configured is retention
    you pay for and stay liable for.
  EOT
  type        = number
  default     = null
}

variable "tags" {
  description = "Tags applied to the bucket"
  type        = map(string)
  default     = {}
}
