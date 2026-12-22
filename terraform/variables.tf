variable "aws_region" {
  description = "Região AWS de provisionamento."
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Nome do ambiente (usado em tags)."
  type        = string
  default     = "prod"
}

variable "vpc_cidr" {
  description = "CIDR block da VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "availability_zones" {
  description = "AZs utilizadas pelas subnets."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]
}

variable "public_subnet_cidrs" {
  description = "CIDRs das subnets públicas (ALB e NAT Gateway)."
  type        = list(string)
  default     = ["10.0.0.0/20", "10.0.16.0/20"]
}

variable "private_subnet_cidrs" {
  description = "CIDRs das subnets privadas (tasks ECS Fargate)."
  type        = list(string)
  default     = ["10.0.128.0/20", "10.0.144.0/20"]
}

variable "ecr_repositories" {
  description = "Nomes dos repositórios ECR privados."
  type        = list(string)
  default = [
    "mekano-observability/grafana",
    "mekano-observability/prometheus",
    "mekano-observability/loki",
    "mekano-observability/alloy",
  ]
}

variable "ecr_image_tag_mutability" {
  description = "Mutabilidade das tags das imagens (MUTABLE permite sobrescrever ':latest' no CD)."
  type        = string
  default     = "MUTABLE"

  validation {
    condition     = contains(["MUTABLE", "IMMUTABLE"], var.ecr_image_tag_mutability)
    error_message = "ecr_image_tag_mutability deve ser MUTABLE ou IMMUTABLE."
  }
}

variable "grafana_image_tag" {
  description = "Tag da imagem do Grafana usada na task definition."
  type        = string
  default     = "latest"
}

variable "ecs_cluster_name" {
  description = "Nome do cluster ECS."
  type        = string
  default     = "observability-cluster"
}

variable "ecs_service_name" {
  description = "Nome do serviço ECS do Grafana (deve bater com ECS_SERVICE_GRAFANA no cd.yml)."
  type        = string
  default     = "grafana-task-service"
}

variable "alb_name" {
  description = "Nome do Application Load Balancer."
  type        = string
  default     = "alb-observability"
}

variable "target_group_name" {
  description = "Nome do target group do Grafana."
  type        = string
  default     = "tg-grafana"
}

variable "health_check_path" {
  description = "Caminho de health check do Grafana."
  type        = string
  default     = "/api/health"
}

# As variáveis OIDC/role (github_oidc_subject, terraform_role_name,
# terraform_role_policy_arns) vivem em bootstrap/variables.tf — o role de CI
# pertence ao bootstrap, não à infraestrutura destruível.

# --- SMTP do Grafana (notificações de alerta) --------------------------------
variable "grafana_smtp_enabled" {
  description = "Habilita o envio de e-mail de alertas pelo Grafana."
  type        = bool
  default     = true
}

variable "grafana_smtp_host" {
  description = "Host:porta SMTP usado pelo Grafana."
  type        = string
  default     = "smtp.gmail.com:587"
}

variable "grafana_smtp_user" {
  description = "Usuário SMTP usado pelo Grafana."
  type        = string
  default     = ""
}

variable "grafana_smtp_password" {
  description = "Senha (app password) do usuário SMTP. Nunca commitar."
  type        = string
  sensitive   = true
  default     = ""
}

variable "grafana_smtp_from_address" {
  description = "Endereço remetente dos e-mails de alerta."
  type        = string
  default     = ""
}

variable "grafana_smtp_from_name" {
  description = "Nome exibido no remetente dos e-mails de alerta."
  type        = string
  default     = "Alertas do Grafana"
}

variable "grafana_admin_password" {
  description = "Senha do usuario admin do Grafana. Mantida no task definition para sobreviver a redeploys (o Grafana nao tem volume persistente)."
  type        = string
  sensitive   = true
  nullable    = false

  # Sem default: nenhuma senha versionada. Informe via TF_VAR_grafana_admin_password
  # (no CI, secret GRAFANA_ADMIN_PASSWORD) ou em terraform.tfvars local (ignorado pelo git).
  validation {
    condition     = length(trimspace(var.grafana_admin_password)) >= 12
    error_message = "grafana_admin_password deve ter pelo menos 12 caracteres."
  }
}
