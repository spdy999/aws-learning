output "model_id" {
  description = "Foundation model the sample app should invoke"
  value       = var.model_id
}

output "aws_region" {
  description = "Region the lab is deployed in"
  value       = var.aws_region
}

output "guardrail_id" {
  description = "Guardrail identifier, passed to the Converse API as guardrailIdentifier"
  value       = try(aws_bedrock_guardrail.this[0].guardrail_id, null)
}

output "guardrail_version" {
  description = "Published guardrail version, passed as guardrailVersion"
  value       = try(aws_bedrock_guardrail_version.this[0].version, null)
}

output "invocation_log_group" {
  description = "CloudWatch log group holding prompt/response pairs"
  value       = try(aws_cloudwatch_log_group.invocation[0].name, null)
}

output "invocation_log_bucket" {
  description = "S3 bucket holding invocation logs and large payloads"
  value       = try(aws_s3_bucket.invocation[0].id, null)
}

output "invoke_policy_arn" {
  description = "Attach this to the role or user your application runs as"
  value       = aws_iam_policy.invoke.arn
}

output "invoke_policy_json" {
  description = "Rendered invoke policy, including the region and guardrail conditions"
  value       = data.aws_iam_policy_document.invoke.json
}

output "allowed_regions" {
  description = "Regions the invoke policy permits, via aws:RequestedRegion"
  value       = local.allowed_regions
}

output "log_encryption_key_arn" {
  description = "Customer-managed key encrypting the invocation logs"
  value       = try(aws_kms_key.logs[0].arn, null)
}

output "vpc_endpoint_id" {
  description = "Interface endpoint for bedrock-runtime, used by the aws:SourceVpce condition"
  value       = try(aws_vpc_endpoint.bedrock_runtime[0].id, null)
}

output "vpc_endpoint_dns" {
  description = "Private DNS names the endpoint answers on"
  value       = try(aws_vpc_endpoint.bedrock_runtime[0].dns_entry[*].dns_name, null)
}

output "app_env" {
  description = "Copy-paste environment for bedrock/app/invoke.py"
  value = join(" ", compact([
    "AWS_REGION=${var.aws_region}",
    "BEDROCK_MODEL_ID=${var.model_id}",
    try("GUARDRAIL_ID=${aws_bedrock_guardrail.this[0].guardrail_id}", ""),
    try("GUARDRAIL_VERSION=${aws_bedrock_guardrail_version.this[0].version}", ""),
  ]))
}
