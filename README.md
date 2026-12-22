# observability-stack-opensource

Ferramentas de observabilidade e monitoramento de API Rest - Prometheus, Alloy, Loki e Grafana

## Arquitetura

```mermaid
flowchart TD
    subgraph PLATAFORMA["Plataforma APPLICATION"]
        API["MEKANO-API<br/>(Quarkus / Micrometer)"]
    end

    subgraph AWS["AWS us-east-1 (ECS Fargate)"]
        subgraph COLETA["Coleta"]
            PROM[("Prometheus<br/>9090 — privado")]
            ALLOY["Alloy gateway<br/>8080/12345 — privado"]
        end

        subgraph ARMAZENAMENTO["Armazenamento"]
            LOKI[("Loki<br/>3100 — privado")]
        end

        subgraph VISUALIZACAO["Visualização"]
            GRAFANA["Grafana<br/>3000"]
        end

        ALB["ALB :80 / :3000"]
        SD["Cloud Map<br/>observability.local"]
    end

    API -->|"Metricas /q/metrics"| PROM
    API -->|"Logs JSON (stdout)"| ALLOY
    PROM --> GRAFANA
    LOKI --> GRAFANA
    GRAFANA --> DASH["Dashboards"]
    GRAFANA --> ALERT["Alertas (email)"]

    ALLOY -->|"loki.write"| SD
    SD --> LOKI
    ALB -->|":3000 (default)"| GRAFANA
    ALB -->|"/loki/* + Bearer token"| ALLOY
    ALB -.->|"sem token → 403"| ALLOY
```

O **MEKANO-API** expõe métricas Micrometer em `/q/metrics`
(via `quarkus-micrometer-registry-prometheus`) e emite logs estruturados em
JSON (`quarkus.log.console.json=true`).

Os artefatos de infraestrutura (VPC, ALB, ECS, Cloud Map, ECR) ficam em
[`terraform/`](terraform/README.md).

## Componentes da stack

| Componente | Papel | Porta | Arquivo de configuração |
| ------------ | ------- | ------- | -------------------------- |
| Prometheus | Faz scrape do endpoint `/q/metrics` (a cada 15s) | 9090 (interno) | `observability/prometheus/prometheus.yml` |
| Grafana Alloy | Gateway de ingestão de logs (Loki push API) | 8080 + 12345 (interno) | `observability/alloy/config.gateway.alloy` |
| Loki | Armazena os logs enviados pelo Alloy | 3100 (interno) | config embutida (`local-config.yaml`) |
| Grafana | Dashboards, datasources e alertas | 3000 (público) | `observability/grafana/provisioning/` |

### Dois papéis do Alloy

| Contexto | Arquivo | O que faz |
| -------- | ------- | --------- |
| **AWS (gateway)** | `config.gateway.alloy` | Escuta a Loki push API em `:8080` e reencaminha ao Loki via `LOKI_PUSH_URL` (descoberto pelo Cloud Map) |
| **Local (compose)** | `config.alloy` | Descobre containers Docker (`discovery.docker`) e encaminha seus logs ao Loki |

### Agente de logs do cluster (EKS)

O **Alloy que roda no cluster EKS** (shipper dos logs dos pods) **não é
provisionado por este repositório**. Ele é versionado no repositório
[Mekano-Infrastructure-K8s](https://github.com/FIAP-SOFTWARE-ARCHITECTURE-TEAM/Mekano-Infrastructure-K8s),
em `k8s/observability/alloy-logs.yaml`, e aplicado manualmente pelo workflow
`.github/workflows/obs-agent.yml` (não pelo CD de push em `main`).

Contrato entre os dois repositórios:

| Item | Origem | Uso |
| ---- | ------ | --- |
| `LOKI_PUSH_URL` | SSM `/mekano/<env>/observability/loki-push-url` | URL do ALB (`/loki/api/v1/push`) usada pelo agente do cluster |
| Token de ingestão | Secrets Manager `mekano/observability/alloy-ingest-token` | Header `Authorization: Bearer <token>` no push |
| Label `service_name` | labels do pod (`app.kubernetes.io/name`) | `mekano-api` para a API e `evolution-api` para a Evolution |

Fluxo: **pods do cluster → Alloy (EKS) → ALB `/loki/*` → Alloy gateway (ECS) → Loki**.
O gateway ECS e o Terraform desta stack **não mudam** quando o agente do cluster é
atualizado. Como o agente depende do ALB, do parâmetro SSM e do secret, a ordem é:
**subir esta stack primeiro** e só depois rodar o workflow `obs-agent.yml` no repo K8s.

Os dashboards e alertas desta stack consultam `{service_name="mekano-api"}` e
`{service_name=~"mekano.*|evolution-api"}`.

## Configuração e provisionamento

- **Prometheus** — `observability/prometheus/docker-entrypoint.sh` gera o
  `prometheus.yml` a partir da env `MEKANO_API_METRICS_URL`
  (formato `[scheme://]host[:porta][/caminho]`). Sem a env, sobe sem target.
  Na compose local o `prometheus.yml` versionado aponta para
  `host.docker.internal:8080/q/metrics`.
- **Alloy (gateway, AWS)** — `config.gateway.alloy`: `loki.source.api` em
  `0.0.0.0:8080` → `loki.write` com `sys.env("LOKI_PUSH_URL")`.
- **Alloy (local)** — `observability/alloy/config.alloy`: descoberta via
  `discovery.docker`, labels `job=docker` e `service_name`, encaminhamento para
  `LOKI_PUSH_URL` (default `http://loki:3100/loki/api/v1/push`, ou o ALB da AWS
  com `LOKI_PUSH_TOKEN`).
- **Grafana datasources** — `observability/grafana/provisioning/datasource.yml`:
  **Prometheus** (data source padrão) e **Loki**. As URLs vêm de `${PROMETHEUS_URL}`
  e `${LOKI_URL}`, resolvidas na hora do container.
- **Grafana dashboards** — `observability/grafana/provisioning/dashboards.yml`:
  auto-provisioning na pasta **APPLICATION API** a partir da pasta
  `grafana/dashboards/`.
- **Grafana alertas** — `observability/grafana/provisioning/alerts/alerting.yml`
  e `contact-points.yml`.

## Dashboards

Pasta: `observability/grafana/dashboards/`

| Dashboard | Arquivo | Conteúdo |
| ----------- | --------- | ---------- |
| `system_metrics` | `system_metrics.json` | Infra do servidor: CPU, memória, GC, threads, pool de conexões, SLA e uptime |
| `OS FLOW TRAFFIC` | `os_flow_monitoring.json` | Tráfego HTTP (req/s, latência, taxas 400/500) e fluxo de ordens de serviço (criadas, transições, tempo por etapa) |
| `LOKI` | `loki.json` | Logs estruturados por camada (OS, Orçamento, Req. Compra/NFe, WhatsApp) e métricas por level (INFO/WARN/ERROR) |
| `Evolution API` | `evolution_api.json` | Integração WhatsApp: volume de eventos, erros/warnings por período, webhooks recebidos e logs dedicados |

A especificação do conteúdo de cada painel está documentada em
`observability/docs/estrutura_dashboard.md`.

## Alertas

Regras provisionadas no `alerting.yml` (grupo de avaliação de 1 min), notificando por email:

| Alerta | Condição |
| -------- | ---------- |
| Mekano API fora do ar (healthcheck) | `up{job="mekano-api"} < 1` por 2 minutos |
| Falhas no processamento de Ordens de Serviço | Logs `ERROR` da API nos últimos 5 minutos |
| Falhas na integração Evolution API / WhatsApp | Logs `ERROR` de Evolution/WhatsApp nos últimos 10 minutos |
| Taxa de erro HTTP 5xx acima de 5% | Taxa de `http_server_requests_seconds_count{status=~"5.."}` > 5% por 5 minutos |
| Latência p95 das APIs acima de 2s | `histogram_quantile(0.95, …)` > 2s por 5 minutos |

Destinatário configurado em `contact-points.yml` (*Dev - Sistema de Alertas*). O envio de email usa as variáveis `GF_SMTP_*` definidas no `docker-compose.yml`.

## Tecnologias

| Camada | Tecnologia |
|--------|------------|
| IaC | Terraform (VPC, ALB, ECS Fargate, Cloud Map, ECR) |
| Execução | AWS ECS Fargate (tasks standalone: loki, alloy, grafana, prometheus) |
| Logs | Grafana Alloy (gateway de ingest) + Loki |
| Métricas | Prometheus (scrape do `/q/metrics` da Mekano-API via API Gateway) |
| Visualização | Grafana (dashboards + alertas por email/SMTP) |
| Descoberta de serviço | AWS Cloud Map (`observability.local`) |
| Desenvolvimento local | Docker Compose (`docker-compose.yml`) |

## APIs (Swagger/Postman)

Este repositório não expõe APIs — é a infraestrutura de observabilidade da plataforma.

- **Visualização**: dashboard do Grafana em produção — `http://<alb-observability>:3000`
  (dashboards provisionados: `evolution-api-whatsapp`, métricas da API e logs)
- **API da plataforma** (consumidora desta stack): Swagger de produção em
  <https://wa6758jsk8.execute-api.us-east-1.amazonaws.com/q/swagger-ui> e coleção
  Postman/Newman no repositório [Mekano-API](https://github.com/FIAP-SOFTWARE-ARCHITECTURE-TEAM/Mekano-API/blob/main/newman/Mekano_API_V2.0.postman_collection.json)

## Como executar (local)

Todos os serviços sobem com o compose:

```powershell
docker compose up -d
```

| Serviço | URL |
| --------- | ----- |
| Grafana (dashboards/alertas) | <http://localhost:3000> |
| Prometheus (métricas) | <http://localhost:9090> |
| Loki (API de logs) | <http://localhost:3100> |
| Alloy (UI de depuração) | <http://localhost:12345> |

### Simulando a MEKANO-API

O stack não sobe a API — você precisa de uma API com `/q/metrics` e logs JSON.
Duas formas de ligar:

#### Opção 1 — tudo local (recomendado)

Suba sua API na porta `8080` da máquina hospedeira. O compose já está pronto
para isso:

- `prometheus` usa `extra_hosts: host.docker.internal:host-gateway` e o
  `prometheus.yml` versionado aponta para `host.docker.internal:8080/q/metrics`;
- `alloy` lê `/var/run/docker.sock` e coleta o `stdout` do container da API,
  desde que ele esteja na mesma rede Docker (ou use a rede `observability-net`
  na API).

```powershell
docker compose up -d
# confira o scrape
(Invoke-WebRequest http://localhost:9090/api/v1/targets).Content
```

#### Opção 2 — híbrida (métricas na AWS, logs para o Loki da AWS)

Tunele a API e informe a URL como `api_metrics_url` em
`terraform/terraform.tfvars`, depois rode o `apply`. O Prometheus do ECS passa a
fazer scrape do túnel:

```powershell
# cloudflared tunnel --url http://localhost:8080   |   ngrok http 8080
terraform -chdir=terraform apply `
  -var 'api_metrics_url=https://<seu-tunnel>/q/metrics'
```

Para os logs, aponte o Alloy do compose para o gateway da AWS (ele coleta o
`stdout` de todos os containers e agora usa `LOKI_PUSH_URL` / `LOKI_PUSH_TOKEN`):

```powershell
$env:LOKI_PUSH_URL   = "http://<alb>/loki/api/v1/push"
$env:LOKI_PUSH_TOKEN = terraform -chdir=terraform output -raw alloy_ingest_token
docker compose up -d --force-recreate alloy
```

> A Opção 2 depende de rede externa e do estado da infraestrutura; para o fluxo
> completo de desenvolvimento, prefira a Opção 1.

## Deploy na AWS

A infraestrutura é gerenciada por Terraform em [`terraform/`](terraform/README.md)
e as imagens pelo workflow `.github/workflows/cd.yml`.

### Senha do admin do Grafana

Não há senha padrão versionada: `grafana_admin_password` é obrigatória (mínimo de
12 caracteres). O `terraform.yml` a lê do secret `GRAFANA_ADMIN_PASSWORD` e falha
logo no início se ele estiver vazio. Localmente, use a variável de ambiente
`TF_VAR_grafana_admin_password`.

### Validação em PR

O workflow `.github/workflows/ci.yml` roda em `pull_request` e em push na `main`:
`terraform fmt -check`, `terraform validate` (sem backend), `tflint`,
`promtool check config`, sintaxe dos dashboards e do compose, e SonarCloud com
quality gate (secret `SONAR_TOKEN`; o passo só é pulado em PR de fork).

> O workflow **CD - Observability** aceita o input **`services`** (`all`,
> `grafana`, `prometheus`, `loki`, `alloy`). Use `grafana` para atualizar apenas
> dashboards, sem reiniciar Prometheus/Loki (o storage deles é efêmero e seria
> zerado). O default continua sendo `all`, preservando o comportamento anterior.

| Onde | URL |
| ---- | --- |
| Grafana | `http://<alb>:3000` (único componente público) |
| Métricas internas | `http://prometheus.observability.local:9090` |
| Logs internos | `http://loki.observability.local:3100` |
| Ingestão de logs | `http://<alb>/loki/api/v1/push` |

### Enviando logs (modelo de ingestão)

O ALB só encaminha `/loki/*` para o gateway do Alloy quando o header
`Authorization: Bearer <token>` está presente; sem o token a resposta é `403`.

```bash
TOKEN=$(terraform -chdir=terraform output -raw alloy_ingest_token)

curl -X POST "http://<alb>/loki/api/v1/push" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "streams": [
      { "stream": { "job": "mekano-api" },
        "values": [ [ "'$(date +%s)000000000'" , "{\"level\":\"INFO\",\"msg\":\"hello\"}" ] ] }
    ]
  }'
```

Variáveis relevantes em `terraform/terraform.tfvars`:

| Variável | Default | Descrição |
| -------- | ------- | --------- |
| `api_metrics_url` | `""` | Endpoint de `/q/metrics` da MEKANO-API no ECS. Vazio = sem scrape. |
| `alloy_ingest_token` | `""` (gera aleatório) | Token do header de ingestão. |
| `ephemeral_storage_gib` | `21` | Disco efêmero (21–200 GiB) por task. |
| `prometheus_cpu` / `prometheus_memory` | `512` / `1024` | Dimensionamento. |
| `loki_cpu` / `loki_memory` | `512` / `1024` | Dimensionamento. |
