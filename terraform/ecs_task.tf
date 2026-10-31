resource "aws_cloudwatch_log_group" "grafana" {
  name              = "/ecs/grafana-task"
  retention_in_days = 14
}

resource "aws_ecs_task_definition" "grafana" {
  family                   = "grafana-task"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.grafana_cpu
  memory                   = var.grafana_memory

  ephemeral_storage {
    size_in_gib = var.ephemeral_storage_gib
  }

  execution_role_arn = aws_iam_role.ecs_task_execution.arn
  task_role_arn      = aws_iam_role.grafana_task.arn

  container_definitions = jsonencode([
    {
      name      = "grafana"
      image     = "${aws_ecr_repository.this["mekano-observability/grafana"].repository_url}:${var.grafana_image_tag}"
      essential = true

      portMappings = [
        {
          containerPort = 3000
          hostPort      = 3000
          protocol      = "tcp"
        }
      ]

      environment = [
        { name = "GF_SERVER_HTTP_ADDR", value = "" },
        { name = "GF_SERVER_HTTP_PORT", value = "3000" },
        { name = "GF_PATHS_PROVISIONING", value = "/etc/grafana/provisioning" },
        { name = "PROMETHEUS_URL", value = "http://prometheus.${var.service_discovery_namespace}:9090" },
        { name = "LOKI_URL", value = "http://loki.${var.service_discovery_namespace}:3100" },
        { name = "GF_SMTP_ENABLED", value = tostring(var.grafana_smtp_enabled) },
        { name = "GF_SMTP_HOST", value = var.grafana_smtp_host },
        { name = "GF_SMTP_USER", value = var.grafana_smtp_user },
        { name = "GF_SMTP_PASSWORD", value = var.grafana_smtp_password },
        { name = "GF_SMTP_FROM_ADDRESS", value = var.grafana_smtp_from_address },
        { name = "GF_SMTP_FROM_NAME", value = var.grafana_smtp_from_name },
        { name = "GF_SECURITY_ADMIN_PASSWORD", value = var.grafana_admin_password }
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.grafana.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "grafana"
        }
      }
    }
  ])
}
