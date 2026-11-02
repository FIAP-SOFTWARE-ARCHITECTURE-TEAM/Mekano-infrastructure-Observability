# ---------------------------------------------------------------------------
# Componentes — imagens, capacidade e comportamento das tasks ECS
# ---------------------------------------------------------------------------
# Todas as variáveis têm default: o workflow terraform.yml roda `plan` sem
# arquivo de tfvars.

# --- Tags de imagem (ECR) ---
variable "prometheus_image_tag" {
  description = "Tag da imagem do Prometheus usada na task definition."
  type        = string
  default     = "latest"
}

variable "loki_image_tag" {
  description = "Tag da imagem do Loki usada na task definition."
  type        = string
  default     = "latest"
}

variable "alloy_image_tag" {
  description = "Tag da imagem do Alloy (gateway) usada na task definition."
  type        = string
  default     = "latest"
}

# --- Nomes dos serviços ECS ---
variable "prometheus_service_name" {
  description = "Nome do serviço ECS do Prometheus (deve bater com ECS_SERVICE_PROMETHEUS no cd.yml)."
  type        = string
  default     = "prometheus-task-service"
}

variable "loki_service_name" {
  description = "Nome do serviço ECS do Loki (deve bater com ECS_SERVICE_LOKI no cd.yml)."
  type        = string
  default     = "loki-task-service"
}

variable "alloy_service_name" {
  description = "Nome do serviço ECS do Alloy (deve bater com ECS_SERVICE_ALLOY no cd.yml)."
  type        = string
  default     = "alloy-task-service"
}

# --- Capacidade das tasks (Fargate) ---
variable "grafana_cpu" {
  description = "vCPU (unidades Fargate) da task do Grafana."
  type        = number
  default     = 512
}

variable "grafana_memory" {
  description = "Memória (MiB) da task do Grafana."
  type        = number
  default     = 1024
}

variable "prometheus_cpu" {
  description = "vCPU (unidades Fargate) da task do Prometheus."
  type        = number
  default     = 512
}

variable "prometheus_memory" {
  description = "Memória (MiB) da task do Prometheus."
  type        = number
  default     = 1024
}

variable "loki_cpu" {
  description = "vCPU (unidades Fargate) da task do Loki."
  type        = number
  default     = 512
}

variable "loki_memory" {
  description = "Memória (MiB) da task do Loki."
  type        = number
  default     = 1024
}

variable "alloy_cpu" {
  description = "vCPU (unidades Fargate) da task do Alloy."
  type        = number
  default     = 256
}

variable "alloy_memory" {
  description = "Memória (MiB) da task do Alloy."
  type        = number
  default     = 512
}

# --- Armazenamento efêmero ---
variable "ephemeral_storage_gib" {
  description = "Disco efêmero (GiB) das tasks Fargate. Sem EFS: dados de Prometheus/Loki são perdidos em redeploy."
  type        = number
  default     = 21

  validation {
    condition     = var.ephemeral_storage_gib >= 21 && var.ephemeral_storage_gib <= 200
    error_message = "ephemeral_storage_gib deve estar entre 21 e 200 (limites do Fargate)."
  }
}

# --- Service discovery compartilhado ---
variable "discovery_environment" {
  description = "Ambiente lógico usado no namespace /mekano/<env>/... do SSM."
  type        = string
  default     = "dev"
}

# --- Métricas do MEKANO-API ---
variable "api_metrics_url" {
  description = "URL completa do endpoint de métricas da API (ex.: https://api.exemplo.com/q/metrics). Vazio = nenhum alvo de scrape (dashboards em NO-DATA)."
  type        = string
  default     = ""
}

# --- Ingestão de logs (gateway do Alloy) ---
variable "alloy_ingest_token" {
  description = "Token exigido pelo ALB no header Authorization: Bearer. Vazio usa o token aleatório gerado pelo Terraform."
  type        = string
  default     = ""

  validation {
    condition     = var.alloy_ingest_token == "" || can(regex("^[A-Za-z0-9_-]{8,128}$", var.alloy_ingest_token))
    error_message = "alloy_ingest_token deve ter de 8 a 128 caracteres alfanuméricos, hífen ou underscore (sem caracteres curinga do ALB)."
  }
}

# --- Descoberta de serviços (Cloud Map) ---
variable "service_discovery_namespace" {
  description = "Namespace privado de DNS usado pela descoberta interna (ex.: prometheus.observability.local)."
  type        = string
  default     = "observability.local"
}

# --- ALB / gateway ---
variable "alloy_target_group_name" {
  description = "Nome do target group do gateway do Alloy."
  type        = string
  default     = "tg-alloy"
}

variable "alloy_ingest_path" {
  description = "Caminho no ALB que roteia para o gateway do Alloy."
  type        = string
  default     = "/loki/*"
}
