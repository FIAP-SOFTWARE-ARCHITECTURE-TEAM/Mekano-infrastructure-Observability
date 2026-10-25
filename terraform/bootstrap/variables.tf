variable "aws_region" {
  description = "Região AWS onde o backend remoto será criado."
  type        = string
  default     = "us-east-1"
}

variable "state_bucket_name" {
  description = "Nome globalmente único do bucket S3 para o state do Terraform."
  type        = string
}

variable "lock_table_name" {
  description = "Nome da tabela DynamoDB usada para lock do state."
  type        = string
  default     = "mekano-observability-tflock"
}

variable "github_oidc_subject" {
  description = "Claim 'sub' aceita pela trust policy do role de Terraform. O GitHub emite o formato repo:<owner>@<owner_id>/<repo>@<repo_id>:ref:<ref> (IDs como proteção anti-replay)."
  type        = string
  default     = "repo:FIAP-SOFTWARE-ARCHITECTURE-TEAM@285525764/Mekano-infrastructure-Observability@1432497218:ref:refs/heads/main"
}

variable "terraform_role_name" {
  description = "Nome do role IAM assumido pelo GitHub Actions via OIDC para rodar o Terraform."
  type        = string
  default     = "MekanoObservabilityTerraformRole"
}

variable "terraform_role_policy_arns" {
  description = "Policies anexadas ao role de Terraform. Default amplo; troque por uma policy escopada se preferir."
  type        = list(string)
  default     = ["arn:aws:iam::aws:policy/AdministratorAccess"]
}

variable "tags" {
  description = "Tags padrão aplicadas aos recursos do backend."
  type        = map(string)
  default = {
    Project   = "observability-stack"
    ManagedBy = "terraform"
    Component = "terraform-backend"
  }
}
