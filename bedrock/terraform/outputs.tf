output "model_id" {
  description = "Foundation model the sample app should invoke"
  value       = var.model_id
}

output "aws_region" {
  description = "Region the lab is deployed in"
  value       = var.aws_region
}

output "allowed_regions" {
  description = "Regions the invoke policy permits, via aws:RequestedRegion"
  value       = local.allowed_regions
}

output "guardrail_id" {
  description = "Guardrail identifier, passed to the API as guardrailIdentifier"
  value       = try(module.guardrail[0].guardrail_id, null)
}

output "guardrail_version" {
  description = "Published guardrail version, passed as guardrailVersion"
  value       = try(module.guardrail[0].version, null)
}

output "invoke_policy_arn" {
  description = "Attach this to the role or user your application runs as"
  value       = module.invoke_policy.policy_arn
}

output "invoke_policy_json" {
  description = "Rendered invoke policy, region and guardrail conditions included"
  value       = module.invoke_policy.policy_json
}

output "invocation_log_group" {
  description = "CloudWatch log group holding prompt and response pairs"
  value       = try(module.invocation_logging[0].log_group_name, null)
}

output "invocation_log_bucket" {
  description = "S3 bucket holding invocation logs and oversized payloads"
  value       = try(module.invocation_logging[0].bucket_name, null)
}

output "log_encryption_key_arn" {
  description = "Customer-managed key encrypting the invocation logs"
  value       = try(module.log_key[0].key_arn, null)
}

output "vpc_endpoint_id" {
  description = "Interface endpoint for bedrock-runtime, used by the aws:SourceVpce condition"
  value       = try(module.bedrock_endpoint[0].endpoint_id, null)
}

output "vpc_endpoint_dns" {
  description = "Private DNS names the endpoint answers on"
  value       = try(module.bedrock_endpoint[0].dns_names, null)
}

output "app_env" {
  description = "Copy-paste environment for the clients in bedrock/app"
  value = join(" ", compact([
    "AWS_REGION=${var.aws_region}",
    "BEDROCK_MODEL_ID=${var.model_id}",
    try("GUARDRAIL_ID=${module.guardrail[0].guardrail_id}", ""),
    try("GUARDRAIL_VERSION=${module.guardrail[0].version}", ""),
  ]))
}
