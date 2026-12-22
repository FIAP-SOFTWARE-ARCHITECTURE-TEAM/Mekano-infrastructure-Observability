# Terraform — Observability Stack (AWS)

Infraestrutura como código do stack de observabilidade: VPC, subnets, NAT/IGW,
security groups, ECR, cluster ECS Fargate, ALB, serviço de discovery privado
(Cloud Map) e as tasks/serviços do **Grafana**, **Prometheus**, **Loki** e
**Alloy**. O role OIDC usado pelo GitHub Actions para rodar o Terraform vive no
`bootstrap/` (state local) — assim, o destroy principal nunca apaga a própria
role que o `terraform.yml` usa para autenticar.

- **Cloud:** AWS
- **Região:** `us-east-1` (N. Virginia)
- **State:** S3 (versionado) + lock no DynamoDB
- **Execução:** local (bootstrap e 1º apply) e GitHub Actions (OIDC)

## Estrutura

```
terraform/
├── bootstrap/                # cria o backend remoto (S3 + DynamoDB) + role OIDC do Actions — state local
├── backend.hcl               # config do backend (bucket/key/region/tabela)
├── versions.tf               # versões do Terraform + providers aws/random + backend
├── providers.tf              # provider aws + default_tags
├── variables.tf              # variáveis de infra (região, VPC, CIDRs, role Terraform)
├── variables_components.tf   # variáveis dos componentes (imagem, CPU/memória, token, etc.)
├── locals.tf                 # prefixo de nomes e tags comuns
├── vpc.tf                    # project-vpc
├── subnets.tf                # subnets públicas e privadas
├── internet_gateway.tf       # project-igw + EIP + NAT Gateway
├── route_tables.tf           # route tables pública/privadas + associações
├── security_groups.tf        # loadbalance-sg + ecs-grafana-sg + ecs-observability-sg
├── ecr.tf                    # repositórios ECR (grafana/prometheus/loki/alloy)
├── ecs_cluster.tf            # observability-cluster
├── service_discovery.tf      # namespace privado observability.local + prometheus/loki
├── alb.tf                    # alb-observability + tg-grafana + tg-alloy + listeners/regras
├── ecs_task.tf               # grafana-task + log group
├── ecs_service.tf            # grafana-task-service
├── prometheus.tf             # log group + prometheus-task + prometheus-task-service
├── loki.tf                   # log group + loki-task + loki-task-service
├── alloy.tf                  # log group + alloy-task + alloy-task-service + token
├── iam.tf                    # execution role das tasks ECS (o role de Terraform/OIDC vive no bootstrap)
├── outputs.tf                # saídas (URLs, nomes de serviço, token de ingestão)
└── docs/TEARDOWN-LEGACY.md
```


## Pré-requisitos

- [Terraform](https://developer.hashicorp.com/terraform/downloads) `>= 1.5`
- [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html)
- Credenciais AWS locais com permissão de administrador **para o bootstrap e o 1º apply**
  (`aws configure`, AWS SSO ou variáveis de ambiente)
- Acesso ao repositório no GitHub para configurar *secrets*

> As credenciais de admin só são necessárias nas etapas 1 e 3. Depois disso, o
> Apply/Destroy podem rodar pelo GitHub Actions via OIDC, sem chaves estáticas.

---

## Passo a passo

### 1. Bootstrap do backend remoto

O Terraform não consegue criar o bucket que guarda o próprio state. Por isso o
backend é criado uma vez, com state local, em `terraform/bootstrap/`. O bootstrap
também cria o role OIDC `MekanoObservabilityTerraformRole` (usado pelo `terraform.yml`)
— vivendo aqui, ele sobrevive ao destroy da infra principal.

```powershell
cd terraform/bootstrap
Copy-Item terraform.tfvars.example terraform.tfvars

# Os nomes no exemplo já estão definidos para este projeto.
terraform init
terraform apply
```

Guarde a saída — ela traz o bloco pronto para o backend e o ARN do role:

```powershell
terraform output backend_config
terraform output terraform_role_arn   # role que o GitHub Actions vai assumir
```

Copie esses valores para `terraform/backend.hcl`.

### 2. Teardown da infraestrutura legada

Se a conta já possui recursos criados manualmente com os mesmos nomes (cluster,
ECR, ALB, VPC etc.), **o `apply` falharia com "already exists"**.

> `terraform destroy` **não** serve para isso: ele só remove o que está no state.
> Como os recursos manuais não estão no state, é preciso removê-los antes.

Siga a ordem documentada em [`docs/TEARDOWN-LEGACY.md`](docs/TEARDOWN-LEGACY.md).
**Não** remova o Identity Provider OIDC nem os roles do GitHub já existentes.

### 3. Primeiro apply (local)

```powershell
cd terraform
Copy-Item terraform.tfvars.example terraform.tfvars   # ajuste se necessário
terraform init -backend-config=backend.hcl
# Obrigatória, sem valor padrão (mínimo de 12 caracteres); nunca versione o valor.
$env:TF_VAR_grafana_admin_password = Read-Host "Senha do admin do Grafana" -MaskInput
terraform plan
terraform apply
```

Ao final, anote os outputs relevantes:

```powershell
terraform output grafana_url_http
terraform output ecr_repository_urls

# Secret de ingestão de logs (header Authorization: Bearer)
terraform output -raw alloy_ingest_url
terraform output -raw alloy_ingest_token
```

> O token de ingestão é **sensível**: não aparece em plan/log, apenas no state e
> nesses outputs. Se você definiu `alloy_ingest_token` em `terraform.tfvars`,
> esse é o valor usado; senão, o aleatório gerado pelo Terraform.

### 4. Configurar secrets no GitHub

Em **Settings → Secrets and variables → Actions**:

| Secret | Valor | Usado por |
| --- | --- | --- |
| `AWS_ROLE_TO_ASSUME` | `arn:aws:iam::563691830014:role/github-actions-mekano-observability-deploy-role` | `cd.yml` |
| `AWS_TERRAFORM_ROLE_TO_ASSUME` | `arn:aws:iam::563691830014:role/MekanoObservabilityTerraformRole` | `terraform.yml` |
| `GRAFANA_ADMIN_PASSWORD` | senha do usuário `admin` do Grafana (mínimo de 12 caracteres) | `terraform.yml` |
| `SONAR_TOKEN` | token do SonarCloud | `ci.yml` |

Nenhuma chave de acesso estática é necessária — o acesso à AWS usa OIDC.

Sem o secret `GRAFANA_ADMIN_PASSWORD`, o `terraform.yml` falha logo no início.
O `destroy` local também exige a variável `TF_VAR_grafana_admin_password`.

### 5. Primeiro deploy das imagens

A task definition usa a tag `latest` do ECR. As imagens precisam existir para o
Grafana ficar saudável. Rode o workflow **CD - Observability** (`cd.yml`) uma vez
(Actions → CD - Observability → Run workflow). Ele builda e envia
Grafana/Prometheus/Loki/Alloy para o ECR e força um novo deployment no serviço.

### 6. Provisionamento pelo GitHub Actions

O workflow **Terraform - Observability** (`terraform.yml`) é manual
(`workflow_dispatch`) e tem um input `action`:

| Ação | O que faz |
| --- | --- |
| `plan` | `init` + `fmt -check` + `validate` + `plan` (sem alterar nada) |
| `apply` | aplica as mudanças |
| `destroy` | destrói toda a infraestrutura (exige `confirm=destroy`) |

O `concurrency` do workflow impede execuções simultâneas sobre o mesmo state.

---

## Desprovisionamento (destroy)

O `destroy` pode ser executado de duas formas:

- **GitHub Actions:** workflow *Terraform - Observability*, `action=destroy`,
  `confirm=destroy`.
- **Local:** `terraform destroy` dentro de `terraform/`.

### Ordem lógica (o Terraform respeita automaticamente)

Graças às referências implícitas (IDs) entre recursos, o Terraform resolve a
ordem correta de destruição:

1. **ECS Services** (`grafana-task-service`, `prometheus-task-service`,
   `loki-task-service`, `alloy-task-service`) — param e liberam as **ENIs**
   criadas pelas tasks Fargate nas subnets privadas.
2. **Namespace do Cloud Map** e serviços `prometheus`/`loki`.
3. **ALB**, listeners, regras de ingestão, target groups.
4. **NAT Gateway** → release do **Elastic IP**.
5. **Internet Gateway** (detach da VPC).
6. **Route tables**, **subnets** e **security groups**.
7. **VPC**.
8. **ECR** (`force_delete = true` apaga mesmo com imagens).
9. Role de execução ECS. (O role `MekanoObservabilityTerraformRole` **não** é destruído — vive no bootstrap.)

> **A ordem acima é a dependência do grafo, não a ordem de criação.** Se você
> quiser destruir componente a componente (ex.: só o Alloy), use
> `terraform destroy -target=...`.

### Pontos de atenção no destroy

- **ENIs presas:** se as tasks do Fargate não forem encerradas, as ENIs permanecem
  e travam a remoção das subnets/VPC. Aguarde o serviço chegar a `0` tasks.
- **NAT Gateway / Internet Gateway:** precisam sair antes da VPC; a ordem já é
  garantida pelas referências.
- **ECR com imagens:** resolvido com `force_delete = true`.
- **State:** garanta que está usando o mesmo backend (`backend.hcl`) do apply;
  para runs no Actions, o state está no S3.
- **Bootstrap:** o bucket de state, a tabela de lock e o role
  `MekanoObservabilityTerraformRole` **não** são destruídos pelo `destroy` do diretório
  principal (pertencem ao projeto separado em `terraform/bootstrap/`). O role
  precisa sobreviver para que o próprio `terraform.yml` consiga autenticar em
  runs futuros. Para zerar tudo (só quando não for mais usar): `cd
  terraform/bootstrap && terraform destroy` — depois disso, um novo provisionamento
  exige recriar o backend e o role via bootstrap antes de qualquer apply.

---

## Observações e tradeoffs

- **Grafana na porta 3000 exposto publicamente:** o ALB libera `3000/tcp` de
  `0.0.0.0/0` conforme especificação. Em produção, restrinja o SG do ALB, use
  HTTPS/ACM e autenticação.
- **Só o Grafana é público.** Prometheus, Loki e Alloy ficam em subnets privadas
  e não têm porta exposta no ALB, exceto o gateway de ingestão (`/loki/*`).
- **Auth da ingestão via ALB, sem sidecar:** em vez de um nginx de reverso
  (que exigiria um 5º repositório ECR ou imagem combinada com risco
  glibc/musl), as regras `loki_ingest_authorized` / `loki_ingest_forbidden`
  exigem `Authorization: Bearer <token>` no caminho `/loki/*`. Requisições sem
  o token recebem `403` e nunca chegam ao Alloy.
- **Token visível no state e em `describe-rule`:** o valor fica no state do
  Terraform e nas regras do listener do ALB. Quem tem permissão de
  `elasticloadbalancing:DescribeRules` enxerga o token. Em produção, prefira
  WAF ou mTLS.
- **Sem TLS:** tudo é `HTTP` na porta 80/3000. Adicione ACM + listener HTTPS
  antes de expor dados sensíveis.
- **Armazenamento efêmero (sem EFS):** Prometheus e Loki usam `ephemeral_storage`
  (padrão 21 GiB, até 200). Em redeploy/redistribuição os dados são perdidos —
  intencional nesta fase.
- **Loki sem health check do container:** a imagem `grafana/loki:3.5.0` é
  distroless (`/bin/sh`, mas sem `curl`/`wget`), então não há como fazer um
  health check HTTP interno. O Loki é coberto apenas pelo health check de
  serviço/Discovery; em falha, o Grafana mostra a datasource como indisponível.
- **Alloy sem `curl`:** o health check do ALB em `/-/ready` é feito na porta
  `12345` (servidor HTTP nativo do Alloy), não no de ingestão.
- **Prometheus sem UI pública:** acessível só de dentro da VPC
  (`http://prometheus.observability.local:9090`).
- **NAT único em `us-east-1a`:** as rotas das duas subnets privadas apontam para o
  mesmo NAT. Se a AZ-a falhar, a saída de rede da AZ-b é afetada.
- **Role de Terraform amplo:** por padrão usa `AdministratorAccess`. Substitua por
  uma policy escopada via `terraform_role_policy_arns` (em
  `bootstrap/variables.tf` / `bootstrap/terraform.tfvars`) se necessário.
- **Trust policy restrita a `main`:** o role de Terraform aceita apenas a claim
  `repo:FIAP-SOFTWARE-ARCHITECTURE-TEAM@285525764/Mekano-infrastructure-Observability@1432497218:ref:refs/heads/main`.
  O formato inclui os IDs de owner/repo (`repo:<owner>@<owner_id>/<repo>@<repo_id>:ref:<ref>`)
  — o GitHub passou a emitir a `sub` assim como proteção anti-replay; o valor real
  aparece no log do passo "Debug OIDC claims" do workflow (veja o guia em
  `docs/First-Run-Project-Tutorial.md`). Para testar em outra branch, ajuste
  `github_oidc_subject` (em `bootstrap/variables.tf` / `bootstrap/terraform.tfvars`)
  e rode um apply no bootstrap.
- **Execution role própria:** usamos `observability-ecs-task-execution-role` (em
  vez do `ecsTaskExecutionRole` padrão) para evitar colisão com o role que o
  console da AWS costuma criar automaticamente.
