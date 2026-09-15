output "endpoint_id" {
  description = "Endpoint id, used as the aws:SourceVpce IAM condition value"
  value       = aws_vpc_endpoint.this.id
}

output "security_group_id" {
  description = "Security group attached to the endpoint, created or passed in"
  value       = try(aws_security_group.this[0].id, null)
}

output "dns_names" {
  description = "Private DNS names the endpoint answers on"
  value       = aws_vpc_endpoint.this.dns_entry[*].dns_name
}

output "network_interface_ids" {
  description = "ENIs backing the endpoint, one per subnet"
  value       = aws_vpc_endpoint.this.network_interface_ids
}
