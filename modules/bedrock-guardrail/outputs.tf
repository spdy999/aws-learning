output "guardrail_arn" {
  description = "ARN of the guardrail"
  value       = aws_bedrock_guardrail.this.guardrail_arn
}

output "guardrail_id" {
  description = "Short identifier, passed to the API as guardrailIdentifier"
  value       = aws_bedrock_guardrail.this.guardrail_id
}

output "version" {
  description = "Published version, passed to the API as guardrailVersion"
  value       = aws_bedrock_guardrail_version.this.version
}

output "condition_value" {
  description = <<-EOT
    Value for the bedrock:GuardrailIdentifier IAM condition key. The ":<version>"
    suffix pins callers to the published version rather than the Draft.
  EOT
  value       = "${aws_bedrock_guardrail.this.guardrail_arn}:${aws_bedrock_guardrail_version.this.version}"
}
