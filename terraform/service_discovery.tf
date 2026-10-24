# Descoberta de serviços: o Grafana fala com Prometheus/Loki pelos nomes
# <servico>.<namespace> resolvidos pelo DNS privado do Cloud Map.

resource "aws_service_discovery_private_dns_namespace" "main" {
  name        = var.service_discovery_namespace
  description = "Namespace privado do stack de observabilidade (Grafana -> Prometheus/Loki, Alloy -> Loki)."
  vpc         = aws_vpc.main.id

  tags = {
    Name = var.service_discovery_namespace
  }
}

resource "aws_service_discovery_service" "prometheus" {
  name = "prometheus"

  dns_config {
    namespace_id = aws_service_discovery_private_dns_namespace.main.id

    dns_records {
      ttl  = 60
      type = "A"
    }

    routing_policy = "MULTIVALUE"
  }

  tags = {
    Name = "prometheus"
  }
}

resource "aws_service_discovery_service" "loki" {
  name = "loki"

  dns_config {
    namespace_id = aws_service_discovery_private_dns_namespace.main.id

    dns_records {
      ttl  = 60
      type = "A"
    }

    routing_policy = "MULTIVALUE"
  }

  tags = {
    Name = "loki"
  }
}
