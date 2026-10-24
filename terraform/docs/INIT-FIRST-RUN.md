# Inicialização da infraestrutura na AWS — primeiro run

Guia de continuação do provisionamento do zero da stack de observabilidade.
Status atual: **Terraform e AWS CLI já instalados no Windows**; infraestrutura
na AWS está vazia, exceto o usuário `giovanni-admin`, o Identity Provider OIDC
do GitHub e o role IAM usado pelo `AWS_ROLE_TO_ASSUME` (todos preservados).

- **Região:** `us-east-2`
- **Workflows do GitHub Actions são manuais** (`workflow_dispatch`) — merge em
  `main` não dispara nada por design.
- **Secrets já existentes/ necessários no GitHub**
  (`Settings → Secrets and variables → Actions`):

| Secret | Situação |
| --- | --- |
| `AWS_ROLE_TO_ASSUME` | Já existe (role OIDC de deploy ECR/ECS, preservado na AWS) |
| `AWS_TERRAFORM_ROLE_TO_ASSUME` | **Pendente** — criar no passo 5 com o output do apply |

---

## 1. Merge do PR para `main`

Só versiona o código. Nenhum workflow dispara automaticamente.

## 2. Credenciais AWS locais

Se o `giovanni-admin` ainda não tiver access key: console AWS → IAM → Users →
`giovanni-admin` → Security credentials → Create access key. Depois:

- Acesse o terminal powershell do windows e digite o comando abaixo:

```powershell
aws configure        # Access key ID, Secret, região us-east-2
```

O terminal vai solicitar quatro informações em sequência. Insira-os conforme abaixo:

- AWS Access Key ID [None]: Cole o Access Key ID que você acabou de copiar da AWS e aperte Enter.
- AWS Secret Access Key [None]: Cole a Secret Access Key que você anotou e aperte Enter.
- Default region name [None]: Digite us-east-2 (que é a nossa região definida no guia) e aperte Enter.
- Default output format [None]: Apenas aperte Enter para deixar em branco (o padrão é aceitável).

- No final para conferir se configurou corretamente digite o comando abaixo em um novo terminal:

```powershell
aws sts get-caller-identity   # confirma autenticação
```

## 3. Bootstrap do backend remoto (S3 + DynamoDB + role de CI)

O Terraform não cria o bucket que guarda o próprio state — por isso o mini
projeto em `terraform/bootstrap/` roda uma vez, com state local. Ele também cria
o role OIDC `GitHubActionsTerraformRole` (sobrevive ao destroy principal).

```powershell
cd terraform\bootstrap
Copy-Item terraform.tfvars.example terraform.tfvars
# Edite terraform.tfvars: troque "SEUID" por um sufixo próprio.
# Nome de bucket S3 é único globalmente, ex.:
#   state_bucket_name = "observability-stack-tfstate-giovanni"
terraform init
terraform apply
terraform output backend_config
terraform output terraform_role_arn   # usado no passo 5
```

Copie a saída de `backend_config` e substitua **todo o conteúdo** de
`terraform/backend.hcl`. Nenhum passo manual na AWS Console — o Terraform cria
bucket, tabela e role.

## 4. Primeiro apply da infraestrutura

Cria VPC, subnets, NAT, security groups, ECR, cluster/serviços ECS, ALB,
Cloud Map e a execution role das tasks ECS.

```powershell
cd terraform
Copy-Item terraform.tfvars.example terraform.tfvars   # ajuste apenas se necessário
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
```

> Antes do deploy das imagens, os serviços ECS ficam pendentes/erro porque as
> tags `latest` ainda não existem no ECR. É esperado — o CD (passo 6) resolve.

## 5. Secret `AWS_TERRAFORM_ROLE_TO_ASSUME` no GitHub

```powershell
cd terraform\bootstrap
terraform output terraform_role_arn
# => arn:aws:iam::<conta>:role/GitHubActionsTerraformRole
```

Crie o secret `AWS_TERRAFORM_ROLE_TO_ASSUME` com esse ARN no GitHub.

## 6. Primeiro deploy das imagens (CD manual)

GitHub → Actions → **CD - Observability** (`cd.yml`) → Run workflow.
Builda e envia Grafana/Prometheus/Loki/Alloy ao ECR (tags `$SHA` e `latest`) e
força novo deployment nos 4 serviços ECS.

## 7. Provisionamento contínuo pelo Actions (opcional)

**Terraform - Observability** (`terraform.yml`) → Run workflow com `action`
(`plan`/`apply`/`destroy`). Roda via OIDC com o secret do passo 5.
`destroy` exige `confirm=destroy`.

> A trust policy do role de Terraform só aceita a claim
> `repo:brasilgiovanni@61767099/observability-stack-opensource@1380532969:ref:refs/heads/main` —
> selecione a branch `main` ao disparar o workflow.

---

## Para aprender na console (acompanhamento)

Após o apply, observe: **S3** (bucket de state), **DynamoDB** (tabela de lock),
**VPC**, **ECR** (4 repositórios vazios antes do CD), **ECS** (cluster + 4
serviços), **EC2 → Load Balancers**, **IAM → Identity providers** (OIDC do
GitHub) e **IAM → Roles** (`GitHubActionsTerraformRole`, criado pelo bootstrap).

## Desprovisionamento

Ver `terraform/README.md` (seção Destroy) e `terraform/docs/TEARDOWN-LEGACY.md`.
