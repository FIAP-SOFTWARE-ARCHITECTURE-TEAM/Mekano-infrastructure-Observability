terraform {
  required_version = ">= 1.5.0"

  backend "s3" {
    # Os valores são fornecidos via -backend-config=backend.hcl
    # (ver terraform/backend.hcl e terraform/README.md).
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }

    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}
