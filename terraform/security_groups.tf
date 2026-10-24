resource "aws_security_group" "loadbalancer" {
  name        = "loadbalance-sg"
  description = "Security group do Application Load Balancer."
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = "loadbalance-sg"
  }
}

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.loadbalancer.id
  description       = "HTTP publico"
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_ingress_rule" "alb_grafana" {
  security_group_id = aws_security_group.loadbalancer.id
  description       = "Grafana 3000 publico"
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 3000
  to_port           = 3000
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "alb_all" {
  security_group_id = aws_security_group.loadbalancer.id
  description       = "Saida total para o ECS"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_security_group" "ecs_grafana" {
  name        = "ecs-grafana-sg"
  description = "Security group das tasks ECS do Grafana."
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = "ecs-grafana-sg"
  }
}

resource "aws_vpc_security_group_ingress_rule" "ecs_grafana_from_alb" {
  security_group_id            = aws_security_group.ecs_grafana.id
  description                  = "Grafana 3000 somente do ALB"
  referenced_security_group_id = aws_security_group.loadbalancer.id
  from_port                    = 3000
  to_port                      = 3000
  ip_protocol                  = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "ecs_grafana_all" {
  security_group_id = aws_security_group.ecs_grafana.id
  description       = "Saida total (ECR, CloudWatch, internet via NAT)"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# --- Tasks de Prometheus, Loki e Alloy ---------------------------------------
resource "aws_security_group" "observability_tasks" {
  name        = "ecs-observability-sg"
  description = "Security group das tasks ECS de Prometheus, Loki e Alloy."
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = "ecs-observability-sg"
  }
}

resource "aws_vpc_security_group_egress_rule" "observability_all" {
  security_group_id = aws_security_group.observability_tasks.id
  description       = "Saida total (ECR, CloudWatch, internet via NAT)"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_vpc_security_group_ingress_rule" "observability_alb_ingest" {
  security_group_id            = aws_security_group.observability_tasks.id
  description                  = "Gateway do Alloy 8080 somente do ALB"
  referenced_security_group_id = aws_security_group.loadbalancer.id
  from_port                    = 8080
  to_port                      = 8080
  ip_protocol                  = "tcp"
}

resource "aws_vpc_security_group_ingress_rule" "observability_alb_health" {
  security_group_id            = aws_security_group.observability_tasks.id
  description                  = "Health check do ALB no servidor HTTP do Alloy (12345)"
  referenced_security_group_id = aws_security_group.loadbalancer.id
  from_port                    = 12345
  to_port                      = 12345
  ip_protocol                  = "tcp"
}

resource "aws_vpc_security_group_ingress_rule" "observability_from_grafana_metrics" {
  security_group_id            = aws_security_group.observability_tasks.id
  description                  = "Grafana_Prometheus_9090"
  referenced_security_group_id = aws_security_group.ecs_grafana.id
  from_port                    = 9090
  to_port                      = 9090
  ip_protocol                  = "tcp"
}

resource "aws_vpc_security_group_ingress_rule" "observability_from_grafana_logs" {
  security_group_id            = aws_security_group.observability_tasks.id
  description                  = "Grafana_Loki_3100"
  referenced_security_group_id = aws_security_group.ecs_grafana.id
  from_port                    = 3100
  to_port                      = 3100
  ip_protocol                  = "tcp"
}

resource "aws_vpc_security_group_ingress_rule" "observability_internal" {
  security_group_id            = aws_security_group.observability_tasks.id
  description                  = "Trafego interno entre as tasks (Alloy_Loki_Prometheus)"
  referenced_security_group_id = aws_security_group.observability_tasks.id
  ip_protocol                  = "-1"
}
