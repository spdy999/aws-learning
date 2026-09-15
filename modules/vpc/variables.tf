variable "name" {
  description = "Name prefix for the VPC and its subnets"
  type        = string
}

variable "cidr_block" {
  description = "CIDR for the VPC"
  type        = string
  default     = "10.20.0.0/16"
}

variable "private_subnet_cidrs" {
  description = "Private subnet CIDRs, spread one per availability zone"
  type        = list(string)
  default     = []
}

variable "public_subnet_cidrs" {
  description = <<-EOT
    Public subnet CIDRs. Creating any public subnet also creates an internet
    gateway and a route to it. Leave empty for a fully private VPC, which is
    what a workload reached only through interface endpoints wants.
  EOT
  type        = list(string)
  default     = []
}

variable "enable_dns_support" {
  description = "Required for private DNS on interface endpoints"
  type        = bool
  default     = true
}

variable "enable_dns_hostnames" {
  description = <<-EOT
    Also required for private DNS on interface endpoints. With this off the
    service hostname keeps resolving to the public endpoint and traffic
    silently continues over the internet — the endpoint exists but is unused.
  EOT
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags applied to every resource in the module"
  type        = map(string)
  default     = {}
}
