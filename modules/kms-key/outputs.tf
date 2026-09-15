output "key_arn" {
  description = "ARN of the key"
  value       = aws_kms_key.this.arn
}

output "key_id" {
  description = "Key id"
  value       = aws_kms_key.this.key_id
}

output "alias_name" {
  description = "Alias, including the alias/ prefix"
  value       = aws_kms_alias.this.name
}
