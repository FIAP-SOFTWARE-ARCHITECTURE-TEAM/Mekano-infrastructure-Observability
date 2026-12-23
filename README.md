# Mekano - Observabilidade

Pilha de observabilidade dos cinco serviços do Mekano (RN-056, CR-012, ADR-026), em Kubernetes, no namespace `observability`: Prometheus (métricas), Loki (logs), Tempo (traces), Alloy (coleta de logs) e Grafana (painéis e alertas).

Substitui a pilha anterior em AWS ECS (Terraform), removida deste repositório.

## Arquitetura

```mermaid
flowchart LR
    subgraph mekano["namespace mekano"]
        S["OS, Billing, Registry, Supplies, Execution"]
    end
    subgraph obs["namespace observability"]
        P[(Prometheus)]
        A[Alloy]
        L[(Loki)]
        T[(Tempo)]
        G[Grafana]
    end
    P -->|"/q/metrics"| S
    A -->|"logs pela API do Kubernetes"| S
    A --> L
    S -->|"OTLP gRPC :4317"| T
    G --> P
    G --> L
    G --> T
```

## Contrato com os serviços

| Item | Como o serviço atende |
|------|------------------------|
| Métricas | `/q/metrics` e anotações `prometheus.io/scrape`, `path` e `port` no pod |
| Identificação | rótulo do pod `app.kubernetes.io/name: mekano-<servico>-service`, que vira o rótulo `app` |
| Logs | JSON no stdout, com `service`, `traceId` e `mdc.correlationId` |
| Traces | OTLP para `http://tempo.observability.svc.cluster.local:4317` (`OTEL_EXPORTER_OTLP_ENDPOINT`; `OTEL_SDK_DISABLED=true` desliga) |
| Filas | atributos `traceparent` e `X-Correlation-Id` nas mensagens SNS/SQS |

## Segurança e retenção

- Nenhum componente tem Ingress; todos os Services são `ClusterIP`.
- A senha do Grafana vem do Secret `grafana-admin`; não há senha versionada. A senha antiga, que já foi versionada, deve ser considerada comprometida e não pode ser reutilizada.
- Prometheus, Loki e Tempo guardam 7 dias em volumes persistentes.
- RBAC: leitura de pods e de logs só no namespace `mekano`; dos nós, apenas as métricas do kubelet.

## Painéis e alertas

- Um painel por serviço (`Mekano - <serviço>`): taxa, erros, duração (p50, p95, p99), JVM, CPU e memória dos pods e logs.
- `Mekano - fluxo de OS`: passos do fluxo, falhas, traces que atravessam filas e logs filtrados por `X-Correlation-Id`.
- Alertas (`k8s/base/config/grafana/alerting/rules.yml`): serviço fora, 5xx acima de 5%, p95 acima de 2 s e falha definitiva de processamento ou mensagem enviada à DLQ (RN-048). Sem dados não é tratado como saudável (`noDataState: Alerting`).

Limite conhecido: os alertas de DLQ usam os contadores das aplicações. A profundidade das filas DLQ na AWS não é coletada.

## Deploy no EKS

Manual, pelo workflow **CD - Observability** (`workflow_dispatch`). Nenhum push implanta.

| Tipo | Nome | Uso |
|------|------|-----|
| Secret | `GRAFANA_ADMIN_PASSWORD` | obrigatório, 12 caracteres ou mais |
| Secret | `GF_SMTP_USER`, `GF_SMTP_PASSWORD` | opcionais; sem eles os alertas não enviam e-mail |
| Variável | `AWS_ROLE_ARN` | role OIDC com acesso ao cluster |
| Variável | `AWS_REGION`, `EKS_CLUSTER_NAME` | opcionais (`us-east-1`, `mekano-eks`) |

`k8s/base` é a base (usa a StorageClass padrão, como no cluster local) e `k8s/overlays/eks` cria a classe `observability-gp3`, usada pelo workflow. Pré-requisitos no cluster: o driver EBS CSI (já criado pelo repositório da OS) e capacidade para a pilha (pedidos de cerca de 1,2 GiB de memória).

Acesso ao Grafana:

```sh
kubectl -n observability port-forward svc/grafana 3000:3000
```

## Uso local

Com o ambiente `mekano-e2e` (os cinco serviços em Docker Compose), usando a mesma configuração do cluster:

```sh
export GRAFANA_ADMIN_PASSWORD=<senha-local>
docker compose -p mekano-e2e -f docker-compose.yml -f docker-compose.observability.yml up -d --build
```

O comando roda na pasta `mekano-e2e`, cujo `docker-compose.observability.yml` inclui o `docker-compose.yml` deste repositório. Portas em `127.0.0.1`: Grafana 13000, Prometheus 19090, Loki 13100, Tempo 13200.

## CI

`kustomize build` e `kubeconform`, validação das configurações do Prometheus, Loki, Tempo e Alloy, sintaxe dos painéis, alertas e compose, e SonarCloud com quality gate (secret `SONAR_TOKEN`).
