resource "aws_lb" "main" {
  name               = var.alb_name
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.loadbalancer.id]
  subnets            = aws_subnet.public[*].id

  enable_deletion_protection = false

  tags = {
    Name = var.alb_name
  }
}

resource "aws_lb_target_group" "grafana" {
  name        = var.target_group_name
  port        = 3000
  protocol    = "HTTP"
  vpc_id      = aws_vpc.main.id
  target_type = "ip"

  health_check {
    enabled             = true
    path                = var.health_check_path
    port                = "3000"
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 30
    timeout             = 10
    healthy_threshold   = 2
    unhealthy_threshold = 5
  }

  tags = {
    Name = var.target_group_name
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.grafana.arn
  }
}

resource "aws_lb_listener" "grafana" {
  load_balancer_arn = aws_lb.main.arn
  port              = 3000
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.grafana.arn
  }
}

# --- Gateway do Alloy (ingestão de logs) -------------------------------------
resource "aws_lb_target_group" "alloy" {
  name        = var.alloy_target_group_name
  port        = 8080
  protocol    = "HTTP"
  vpc_id      = aws_vpc.main.id
  target_type = "ip"

  health_check {
    enabled  = true
    path     = "/-/ready"
    port     = "12345"
    protocol = "HTTP"
    matcher  = "200"
    interval = 30
    timeout  = 5

    healthy_threshold   = 2
    unhealthy_threshold = 3
  }

  tags = {
    Name = var.alloy_target_group_name
  }
}

# /loki/* com o token correto -> gateway do Alloy.
resource "aws_lb_listener_rule" "loki_ingest_authorized" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 10

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.alloy.arn
  }

  condition {
    path_pattern {
      values = [var.alloy_ingest_path]
    }
  }

  condition {
    http_header {
      http_header_name = "authorization"
      values           = ["Bearer ${local.alloy_ingest_token}"]
    }
  }
}

# /loki/* sem o token -> 403 (nunca chega ao Alloy).
resource "aws_lb_listener_rule" "loki_ingest_forbidden" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 20

  action {
    type = "fixed-response"

    fixed_response {
      content_type = "text/plain"
      message_body = "Forbidden"
      status_code  = "403"
    }
  }

  condition {
    path_pattern {
      values = [var.alloy_ingest_path]
    }
  }
}
