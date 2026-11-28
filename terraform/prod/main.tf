terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  backend "s3" {}
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "incident-tracker"
      ManagedBy = "terraform"
      Stack     = "prod"
    }
  }
}

data "aws_availability_zones" "available" {
  state = "available"
}
