# Catálogo de endpoints dinâmicos compartilhados entre os repositórios Mekano.
#
# O ALB pode receber um novo DNS após destroy/apply. Publicar a URL no SSM
# elimina a necessidade de atualizar manualmente a GitHub Variable
# OBS_LOKI_PUSH_URL no repositório de Kubernetes.

resource "aws_ssm_parameter" "loki_push_url" {
  name        = "/mekano/${var.discovery_environment}/observability/loki-push-url"
  description = "Endpoint de ingestão do Loki/Alloy para os agentes do EKS."
  type        = "String"
  value       = "http://${aws_lb.main.dns_name}/loki/api/v1/push"

  tags = {
    Project     = "mekano"
    Environment = var.discovery_environment
    Component   = "observability"
    ManagedBy   = "terraform"
  }
}
