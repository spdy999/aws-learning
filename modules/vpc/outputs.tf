output "vpc_id" {
  description = "VPC id"
  value       = aws_vpc.this.id
}

output "cidr_block" {
  description = "CIDR of the VPC"
  value       = aws_vpc.this.cidr_block
}

output "private_subnet_ids" {
  description = "Private subnet ids, in the order their CIDRs were given"
  value       = aws_subnet.private[*].id
}

output "public_subnet_ids" {
  description = "Public subnet ids, empty when no public CIDRs were given"
  value       = aws_subnet.public[*].id
}
