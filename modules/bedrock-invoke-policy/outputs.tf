output "policy_arn" {
  description = "Attach this to the role or user the application runs as"
  value       = aws_iam_policy.this.arn
}

output "policy_name" {
  description = "Rendered policy name, including any suffix"
  value       = aws_iam_policy.this.name
}

output "policy_json" {
  description = "Rendered policy document, conditions included"
  value       = data.aws_iam_policy_document.this.json
}

output "attached_to" {
  description = "IAM user the policy was attached to, or null"
  value       = var.attach_to_user
}
