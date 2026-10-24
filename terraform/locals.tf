locals {
  name_prefix = "project"

  common_tags = {
    Project     = "observability-stack"
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}
