terraform {
  required_version = ">= 1.3"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.62"
    }
  }

  # Local state — the KodeKloud playground account is thrown away between
  # sessions, so there is nothing worth persisting to S3.
  backend "local" {}
}

provider "aws" {
  region = var.aws_region
}
