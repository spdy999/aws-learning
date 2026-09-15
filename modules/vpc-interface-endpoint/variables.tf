variable "name" {
  description = "Name prefix for the endpoint and its security group"
  type        = string
}

variable "service_name" {
  description = <<-EOT
    Full endpoint service name, for example
    com.amazonaws.eu-central-1.bedrock-runtime. Any interface-type service
    works: secretsmanager, ecr.api, sqs, kms, sts, and so on.
    `aws ec2 describe-vpc-endpoint-services` lists what a region offers.
  EOT
  type = string
}

variable "vpc_id" {
  description = "VPC the endpoint is created in"
  type        = string
}

variable "subnet_ids" {
  description = <<-EOT
    Subnets to place the endpoint's network interfaces in, one per AZ. Traffic
    from an AZ with no interface crosses AZ boundaries and is billed for it.
  EOT
  type = list(string)
}

variable "allowed_cidr_blocks" {
  description = "CIDRs permitted to reach the endpoint on 443, normally the VPC CIDR"
  type        = list(string)
}

variable "security_group_ids" {
  description = "Existing security groups to use instead of creating one. Empty means create one."
  type        = list(string)
  default     = []
}

variable "private_dns_enabled" {
  description = <<-EOT
    Resolve the service's public hostname to the endpoint's private addresses,
    so existing SDK code needs no change. Requires DNS support and DNS
    hostnames on the VPC.
  EOT
  type    = bool
  default = true
}

variable "policy_json" {
  description = <<-EOT
    Endpoint policy. This is a second enforcement point, evaluated independently
    of the caller's IAM policy — both must allow the call. null leaves the
    default full-access policy in place.
  EOT
  type    = string
  default = null
}

variable "tags" {
  description = "Tags applied to every resource in the module"
  type        = map(string)
  default     = {}
}
