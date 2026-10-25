# O role OIDC do GitHub Actions (MekanoObservabilityTerraformRole) vive no bootstrap
# (terraform/bootstrap/iam.tf) de propósito: o destroy principal não pode apagar
# a própria role que o terraform.yml usa para autenticar.

resource "aws_iam_role" "ecs_task_execution" {
  name        = "observability-ecs-task-execution-role"
  description = "Role de execucao das tasks ECS (pull do ECR + logs no CloudWatch)."

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "ecs_task_execution" {
  role       = aws_iam_role.ecs_task_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}
