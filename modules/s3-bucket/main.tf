# S3 bucket with the settings that should never be an afterthought: public
# access blocked, encryption at rest, and an optional expiry.
#
# Modern AWS defaults are better than they used to be — SSE-S3 and the account
# public access block are on by default now — but stating them here means the
# bucket is correct regardless of account-level settings, and the intent is
# visible in code rather than inherited invisibly.

locals {
  use_kms = var.kms_key_arn != null
}

resource "aws_s3_bucket" "this" {
  bucket        = var.name
  force_destroy = var.force_destroy
  tags          = var.tags
}

resource "aws_s3_bucket_public_access_block" "this" {
  count = var.block_public_access ? 1 : 0

  bucket                  = aws_s3_bucket.this.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = local.use_kms ? "aws:kms" : "AES256"
      kms_master_key_id = var.kms_key_arn
    }

    bucket_key_enabled = local.use_kms ? var.bucket_key_enabled : null
  }
}

resource "aws_s3_bucket_versioning" "this" {
  count = var.versioning_enabled ? 1 : 0

  bucket = aws_s3_bucket.this.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "this" {
  count = var.expiration_days != null ? 1 : 0

  bucket = aws_s3_bucket.this.id

  rule {
    id     = "expire-objects"
    status = "Enabled"

    filter {}

    expiration {
      days = var.expiration_days
    }
  }
}

resource "aws_s3_bucket_policy" "this" {
  count = var.policy_json != null ? 1 : 0

  bucket = aws_s3_bucket.this.id
  policy = var.policy_json

  # block_public_policy rejects a policy AWS reads as public, so the block has
  # to settle before the policy is attached or the apply can race.
  depends_on = [aws_s3_bucket_public_access_block.this]
}
