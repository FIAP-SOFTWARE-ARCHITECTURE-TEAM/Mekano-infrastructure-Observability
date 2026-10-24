resource "aws_cloudwatch_log_group" "loki" {
  name              = "/ecs/loki-task"
  retention_in_days = 14
}

resource "aws_ecs_task_definition" "loki" {
  family                   = "loki-task"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.loki_cpu
  memory                   = var.loki_memory

  ephemeral_storage {
    size_in_gib = var.ephemeral_storage_gib
  }

  execution_role_arn = aws_iam_role.ecs_task_execution.arn

  # Sem container health check: a imagem grafana/loki é distroless e não tem
  # wget/curl nem shell utilizável. Se o processo morrer, o próprio ECS
  # reinicia o container.
  container_definitions = jsonencode([
    {
      name      = "loki"
      image     = "${aws_ecr_repository.this["mekano-observability/loki"].repository_url}:${var.loki_image_tag}"
      essential = true

      portMappings = [
        {
          containerPort = 3100
          hostPort      = 3100
          protocol      = "tcp"
        }
      ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.loki.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "loki"
        }
      }
    }
  ])
}

resource "aws_ecs_service" "loki" {
  name            = var.loki_service_name
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.loki.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = aws_subnet.private[*].id
    security_groups  = [aws_security_group.observability_tasks.id]
    assign_public_ip = false
  }

  service_registries {
    registry_arn = aws_service_discovery_service.loki.arn
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  depends_on = [
    aws_iam_role_policy_attachment.ecs_task_execution,
    aws_service_discovery_private_dns_namespace.main,
  ]
}
