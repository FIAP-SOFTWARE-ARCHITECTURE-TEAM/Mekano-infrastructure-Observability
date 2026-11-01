resource "aws_cloudwatch_log_group" "alloy" {
  name              = "/ecs/alloy-task"
  retention_in_days = 14
}

resource "aws_ecs_task_definition" "alloy" {
  family                   = "alloy-task"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.alloy_cpu
  memory                   = var.alloy_memory

  ephemeral_storage {
    size_in_gib = var.ephemeral_storage_gib
  }

  execution_role_arn = aws_iam_role.ecs_task_execution.arn

  container_definitions = jsonencode([
    {
      name      = "alloy"
      image     = "${aws_ecr_repository.this["mekano-observability/alloy"].repository_url}:${var.alloy_image_tag}"
      essential = true

      # 8080  = loki.source.api (receptor de logs, atrás do ALB)
      # 12345 = UI/servidor HTTP interno, usado pelo health check do target group
      portMappings = [
        {
          containerPort = 8080
          hostPort      = 8080
          protocol      = "tcp"
        }
      ]

      environment = [
        { name = "LOKI_PUSH_URL", value = "http://loki.${var.service_discovery_namespace}:3100/loki/api/v1/push" }
      ]

      command = [
        "run",
        "/etc/alloy/config.alloy",
        "--storage.path=/var/lib/alloy/data",
        "--server.http.listen-addr=0.0.0.0:12345",
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.alloy.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "alloy"
        }
      }
    }
  ])
}

resource "aws_ecs_service" "alloy" {
  name            = var.alloy_service_name
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.alloy.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = aws_subnet.private[*].id
    security_groups  = [aws_security_group.observability_tasks.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.alloy.arn
    container_name   = "alloy"
    container_port   = 8080
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  depends_on = [
    aws_iam_role_policy_attachment.ecs_task_execution,
    aws_lb_listener_rule.loki_ingest_authorized,
    aws_lb_listener_rule.loki_ingest_forbidden,
  ]
}

# --- Token de ingestão de logs ----------------------------------------------
# Usado pelo ALB no header Authorization: Bearer <token> para autorizar o
# push de logs no caminho /loki/*. Sem alloy_ingest_token em tfvars, o valor
# aleatório abaixo é o que vale; leia com `terraform output -raw alloy_ingest_token`.
# O resultado de random_password é sensível, então o local e o output também.
resource "random_password" "alloy_ingest_token" {
  length  = 40
  special = false
}

locals {
  alloy_ingest_token = var.alloy_ingest_token != "" ? var.alloy_ingest_token : random_password.alloy_ingest_token.result
}

resource "aws_secretsmanager_secret" "alloy_ingest_token" {
  name                    = "mekano/observability/alloy-ingest-token"
  description             = "Token de ingestao Alloy/Loki da stack Mekano Observability"
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "alloy_ingest_token" {
  secret_id     = aws_secretsmanager_secret.alloy_ingest_token.id
  secret_string = local.alloy_ingest_token
}
