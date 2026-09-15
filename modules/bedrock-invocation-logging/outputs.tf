output "log_group_name" {
  description = "CloudWatch log group holding prompt and response pairs"
  value       = aws_cloudwatch_log_group.this.name
}

output "log_group_arn" {
  description = "ARN of the log group"
  value       = aws_cloudwatch_log_group.this.arn
}

output "bucket_name" {
  description = "Bucket holding invocation records and oversized payloads"
  value       = var.bucket_name
}

output "role_arn" {
  description = "Role Bedrock assumes to deliver logs"
  value       = aws_iam_role.this.arn
}

output "kms_key_arn" {
  description = "Key encrypting the logs, as passed in"
  value       = var.kms_key_arn
}
