output "alb_dns_name" {
  description = "DNS do Application Load Balancer."
  value       = aws_lb.main.dns_name
}

output "grafana_url_http" {
  description = "URL do Grafana via listener 80."
  value       = "http://${aws_lb.main.dns_name}"
}

output "grafana_url_port_3000" {
  description = "URL do Grafana via listener 3000."
  value       = "http://${aws_lb.main.dns_name}:3000"
}

output "ecr_repository_urls" {
  description = "URLs dos repositórios ECR."
  value       = { for name, repo in aws_ecr_repository.this : name => repo.repository_url }
}

output "ecs_cluster_name" {
  description = "Nome do cluster ECS."
  value       = aws_ecs_cluster.main.name
}

output "ecs_service_name" {
  description = "Nome do serviço ECS do Grafana."
  value       = aws_ecs_service.grafana.name
}

output "task_definition_arn" {
  description = "ARN da task definition do Grafana."
  value       = aws_ecs_task_definition.grafana.arn
}

output "vpc_id" {
  description = "ID da VPC."
  value       = aws_vpc.main.id
}

output "ecs_service_names" {
  description = "Nomes dos serviços ECS (usados no cd.yml)."
  value = {
    grafana    = aws_ecs_service.grafana.name
    prometheus = aws_ecs_service.prometheus.name
    loki       = aws_ecs_service.loki.name
    alloy      = aws_ecs_service.alloy.name
  }
}

output "internal_urls" {
  description = "URLs internas (DNS do Cloud Map) das datasources do Grafana."
  value = {
    prometheus = "http://prometheus.${var.service_discovery_namespace}:9090"
    loki       = "http://loki.${var.service_discovery_namespace}:3100"
  }
}

output "alloy_ingest_url" {
  description = "Endpoint público para enviar logs ao gateway do Alloy (Loki push API)."
  value       = "http://${aws_lb.main.dns_name}/loki/api/v1/push"
}

output "alloy_ingest_token" {
  description = "Token exigido no header Authorization: Bearer para enviar logs."
  value       = local.alloy_ingest_token
  sensitive   = true
}

output "loki_push_url_ssm_parameter" {
  description = "Parâmetro SSM usado pelos agentes do EKS para descobrir o endpoint de ingestão."
  value       = aws_ssm_parameter.loki_push_url.name
}
