# Tutorial de Primeiro Run — Stack de Observabilidade na AWS

Guia completo, passo a passo, para provisionar do zero a stack de observabilidade (Grafana, Prometheus, Loki e Alloy) na AWS: configuração local, backend remoto do Terraform, infraestrutura principal, integração com GitHub Actions e primeiro deploy das imagens.

---

## Contexto e pré-requisitos

- **Região AWS:** `us-east-2`
- **Workflows do GitHub Actions são manuais** (`workflow_dispatch`): fazer merge em `main` não dispara nada por design.
- **Conta AWS:** o usuário administrador `giovanni-admin`, o Identity Provider OIDC do GitHub e o role IAM usado pelo `AWS_ROLE_TO_ASSUME` podem já existir (preservados de execuções anteriores) ou serem criados durante o provisionamento.

### Secrets no GitHub (`Settings → Secrets and variables → Actions`)

| Secret | Situação |
| --- | --- |
| `AWS_ROLE_TO_ASSUME` | Role OIDC de deploy para ECR/ECS. Se a conta já foi usada antes, já existe; caso contrário, é criado pelo Terraform (passo 5). |
| `AWS_TERRAFORM_ROLE_TO_ASSUME` | **Pendente** — criar no passo 6 com o output do apply da infraestrutura principal. |

---

## Passo 1: Merge do PR para `main`

Só versiona o código. Nenhum workflow dispara automaticamente.

## Passo 2: Instalação das ferramentas locais — AWS CLI e Terraform (Windows 11)

Para executar os passos 3 em diante é necessário ter o **AWS CLI v2** e o **Terraform** instalados no Windows 11 (ambos os instaladores abaixo são para Windows 64-bit, o padrão do Windows 11).

### 2.1 AWS CLI v2

1. Acesse a página oficial de instalação: [Installing or updating to the latest version of the AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html).
2. Expanda a seção **Windows** e escolha o instalador **MSI installer — All users** (requer direitos de administrador):
   - Baixe e execute: [https://awscli.amazonaws.com/AWSCLIV2.msi](https://awscli.amazonaws.com/AWSCLIV2.msi)
   - Alternativa sem privilégios de administrador (instala apenas para o usuário atual): [AWSCLIV2-User.msi](https://awscli.amazonaws.com/AWSCLIV2-User.msi).
3. Execute o instalador mantendo as opções padrão (instala em `C:\Program Files\Amazon\AWSCLIV2` e adiciona o comando `aws` ao PATH automaticamente).
4. **Feche e abra novamente o PowerShell** para que o PATH seja atualizado e confira a versão:

```powershell
aws --version
# => aws-cli/2.x.x Python/3.x.x Windows/11 exe/AMD64 prompt/off
```

> **Alternativa rápida** via PowerShell (instala para o usuário atual, sem MSI):
> `irm https://awscli.amazonaws.com/v2/install.ps1 | iex`

### 2.2 Terraform

1. Acesse a página oficial de instalação: [Install Terraform | HashiCorp Developer](https://developer.hashicorp.com/terraform/install).
2. Na seção **Windows**, escolha **Binary download** → **AMD64** (o Windows 11 é 64-bit; ignore a opção 386) e baixe o arquivo `.zip` da versão mais recente.
3. Extraia o conteúdo do `.zip` (o executável `terraform.exe`) para uma pasta fixa, por exemplo: `C:\Tools\terraform`.
4. Adicione essa pasta ao PATH do sistema: **Configurações do Windows** → **Sistema** → **Sobre** → **Configurações avançadas do sistema** → **Variáveis de ambiente** → em **Variáveis do sistema** selecione `Path` → **Editar** → **Novo** → cole o caminho da pasta → **OK** em todas as janelas.
5. **Feche e abra novamente o PowerShell** e confira a versão:

```powershell
terraform --version
# => Terraform v1.x.x
```

> **Alternativa via winget** (gerencia o PATH automaticamente):
> `winget install Hashicorp.Terraform`

## Passo 3: Configuração das credenciais AWS locais (AWS CLI)

Para que sua máquina e o Terraform possam interagir com a conta AWS através do usuário administrador `giovanni-admin`.

### 3.1 Criar a access key no console AWS

1. Acesse o console da AWS e navegue até **IAM** → **Users** → `giovanni-admin`.
2. Clique na aba **Security credentials** e role até a seção **API keys**.
3. Clique em **Create access key**.
4. Selecione o caso de uso **Command Line Interface (CLI)** e clique em **Next**.
5. Insira uma descrição opcional (ex.: `terraform-local-cli`) e clique em **Create access key**.
6. **Importante:** copie o **Access key ID** e a **Secret access key** imediatamente (ou baixe o arquivo `.csv`), pois a chave secreta não será exibida novamente.

### 3.2 Configurar a AWS CLI no PowerShell

Abra o terminal PowerShell e execute:

```powershell
aws configure
```

O terminal solicitará quatro informações em sequência:

- `AWS Access Key ID [None]:` — cole o Access key ID copiado da AWS e pressione Enter.
- `AWS Secret Access Key [None]:` — cole a Secret access key e pressione Enter.
- `Default region name [None]:` — digite `us-east-2` e pressione Enter.
- `Default output format [None]:` — apenas pressione Enter (o padrão é aceitável).

### 3.3 Confirmar a autenticação

Em um novo terminal, valide se a sessão está ativa com o usuário correto:

```powershell
aws sts get-caller-identity
```

- **Critério de sucesso:** o retorno exibe o ARN do usuário `giovanni-admin`.

## Passo 4: Bootstrap do backend remoto (S3 + DynamoDB + role de CI)

O Terraform não cria o bucket que guarda o próprio state — por isso o mini projeto em `terraform/bootstrap/` roda uma vez, com state local. Ele cria o bucket S3 de state, a tabela DynamoDB de lock **e o role OIDC `GitHubActionsTerraformRole`** usado pelo `terraform.yml`. O role vive no bootstrap de propósito: o destroy da infraestrutura principal nunca apaga a própria role que o GitHub Actions usa para autenticar.

```powershell
cd terraform\bootstrap
Copy-Item terraform.tfvars.example terraform.tfvars
```

Edite o arquivo `terraform.tfvars` e troque o placeholder por um nome de bucket (nomes de bucket S3 são únicos globalmente):

```hcl
state_bucket_name = "observability-stack-tfstate-giovanni"
```

Inicialize e aplique o Terraform do bootstrap:

```powershell
terraform init
terraform apply
```

Confirme digitando `yes`.

Após a conclusão, exporte a configuração do backend remoto e o ARN do role de CI:

```powershell
terraform output backend_config
terraform output terraform_role_arn
# => arn:aws:iam::<conta>:role/GitHubActionsTerraformRole
```

Copie a saída do `backend_config` e substitua **todo o conteúdo** do arquivo `terraform/backend.hcl` (na raiz do Terraform) com esses dados. Anote também o ARN do role — ele será usado no passo 6. Nenhum passo manual na AWS Console — o Terraform cria bucket, tabela e role.

## Passo 5: Primeiro apply da infraestrutura principal

Com o backend configurado, subimos a infraestrutura completa: VPC, subnets, NAT, security groups, ECR, cluster e serviços ECS, ALB, Cloud Map e a execution role das tasks ECS.

Retorne à raiz do Terraform e prepare as variáveis:

```powershell
cd terraform
Copy-Item terraform.tfvars.example terraform.tfvars   # ajuste apenas se necessário
```

Inicialize o Terraform conectando ao backend remoto do S3, gere o plano e aplique:

```powershell
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
```

Confirme digitando `yes`.

> **Comportamento esperado:** antes do deploy das imagens (passo 7), os serviços ECS ficam pendentes/em erro porque as tags `latest` ainda não existem no ECR. É normal — o CD resolve.

### Tratamento de exceção: CloudWatch Logs pré-existentes

Se o apply falhar com `ResourceAlreadyExistsException` por log groups do CloudWatch já existentes na conta, importe-os para o gerenciamento do Terraform e execute o apply novamente:

```powershell
terraform import aws_cloudwatch_log_group.alloy "/ecs/alloy-task"
terraform import aws_cloudwatch_log_group.loki "/ecs/loki-task"
terraform import aws_cloudwatch_log_group.prometheus "/ecs/prometheus-task"
```

## Passo 6: Secret `AWS_TERRAFORM_ROLE_TO_ASSUME` no GitHub

Para permitir que o GitHub Actions execute o Terraform de forma automatizada via OIDC, use o ARN do role criado pelo bootstrap (passo 4). Na pasta `terraform\bootstrap`, execute:

```powershell
terraform output terraform_role_arn
# => arn:aws:iam::<conta>:role/GitHubActionsTerraformRole
```

Cadastre o secret no repositório (`brasilgiovanni/observability-stack-opensource`):

1. Acesse **Settings** → **Secrets and variables** → **Actions**.
2. Clique em **New repository secret**.
3. Nome: **`AWS_TERRAFORM_ROLE_TO_ASSUME`**.
4. Valor: o ARN obtido no comando anterior. Salve.

## Passo 7: Primeiro deploy das imagens (CD manual)

Para realizar o build local das imagens (Grafana, Prometheus, Loki e Alloy), enviá-las ao ECR (tags `$SHA` e `latest`) e forçar novo deployment nos 4 serviços ECS:

1. No GitHub, acesse a aba **Actions**.
2. Na barra lateral esquerda, clique no workflow **CD - Observability** (`cd.yml`).
3. Clique em **Run workflow**, selecione a branch **`main`** e clique no botão verde **Run workflow**.

## Passo 8: Provisionamento contínuo pelo GitHub Actions (opcional)

Com o secret do passo 6 cadastrado, o workflow **Terraform - Observability** (`terraform.yml`) pode rodar o Terraform de forma automatizada via OIDC:

1. **Actions** → **Terraform - Observability** → **Run workflow**.
2. Informe o campo `action` com o valor desejado: `plan`, `apply` ou `destroy`.
3. Para `destroy`, informe também `confirm=destroy`.

> **Atenção:** a trust policy do role de Terraform só aceita a claim `repo:brasilgiovanni@61767099/observability-stack-opensource@1380532969:ref:refs/heads/main` — sempre selecione a branch `main` ao disparar o workflow. O GitHub inclui os IDs de owner/repo na claim como proteção anti-replay; veja como descobrir o valor correto em qualquer repositório logo abaixo do troubleshooting.
>
> **Nota:** o role `GitHubActionsTerraformRole` vive no `terraform/bootstrap/` (state local) — por isso o `destroy` via Actions não o apaga e os runs seguintes continuam autenticando normalmente.

### Troubleshooting: `Could not assume role with OIDC: Not authorized to perform sts:AssumeRoleWithWebIdentity`

Se o workflow falhar no passo de credenciais com esse erro, a AWS recebeu o token OIDC mas a trust policy do role o rejeitou (ou o role não existe). O workflow imprime diagnósticos automáticos nos passos **Debug OIDC claims** e **Diagnóstico: trust policy esperada x secret** — confira o log do run e siga a checklist:

1. **Branch correta:** o run precisa ser disparado de `main`. No log, o passo *Debug OIDC claims* deve mostrar `"sub": "repo:brasilgiovanni@61767099/observability-stack-opensource@1380532969:ref:refs/heads/main"` e `"aud": "sts.amazonaws.com"`. Qualquer divergência (outra branch, fork, outro repo) rejeita o token.
2. **Secret correto:** no passo *Diagnóstico*, o **account id extraído do ARN** do secret deve ser a conta do projeto (`563691830014`) e o **role name** deve ser `GitHubActionsTerraformRole`. O valor do secret deve ser igual ao output do bootstrap:
   ```powershell
   cd terraform\bootstrap
   terraform output terraform_role_arn
   ```
3. **Role existe:** no seu terminal (AWS CLI configurado):
   ```powershell
   aws iam get-role --role-name GitHubActionsTerraformRole
   ```
   Se retornar `NoSuchEntity`, o role não foi criado/foi apagado — rode um `terraform apply` em `terraform/bootstrap` para recriá-lo.
4. **Sem drift:** após o auth funcionar, o passo *Trust policy real do role no AWS (drift check)* imprime a policy vigente na AWS — compare com a de `terraform/bootstrap/iam.tf`.

### Como descobrir a claim `sub` correta (este repositório ou qualquer outro)

O GitHub emite a claim `sub` no formato `repo:<owner_id>@<owner>/<repo_id>@<repo>:ref:<ref>` — os IDs existem como proteção contra replay de tokens e tornaram o formato antigo (`repo:owner/repo:ref:...`) obsoleto. Em uma nova implementação (outro repositório, outra conta), use um destes dois métodos certeiros:

**1. Ground truth — o log do próprio GitHub Actions (recomendado).**
Qualquer workflow com `permissions: id-token: write` pode decodificar exatamente o token que a AWS vai receber. O `terraform.yml` já faz isso no passo **Debug OIDC claims**: dispare um `action=plan` (não precisa de infra alguma — o passo só conversa com o GitHub, não com a AWS) e copie o `sub` exibido no log. Esse valor, colado na trust policy, é por definição o correto.

**2. API do GitHub — sem rodar nenhum workflow.**
Com o GitHub CLI autenticado (`gh`):

```powershell
# ID do owner (para conta pessoal, o "org id" da claim é o id do usuário)
gh api /users/brasilgiovanni --jq .id
# ID do repositório
gh api /repos/brasilgiovanni/observability-stack-opensource --jq .id
```

Sem `gh`, o mesmo resultado vem de `GET https://api.github.com/users/{owner}` e `GET https://api.github.com/repos/{owner}/{repo}` (campo `id` — o endpoint do repo exige autenticação se o repositório for privado). Monte a claim:

```text
repo:<owner_id>@<owner>/<repo_id>@<repo>:ref:refs/heads/main
```

> **Nota (roles fora do Terraform):** o role de deploy do CD (`AWS_ROLE_TO_ASSUME`) **não** é gerenciado pelo Terraform deste projeto — ele foi corrigido manualmente na console com o mesmo formato de claim. Em futuros repositórios, o role de CD precisará do mesmo tratamento: descubra a `sub` real pelo método 1 e atualize a trust policy dele na console (ou IaC).

## Passo 9: Ajuste preventivo do Prometheus (variáveis vazias)

Para evitar que o container do Prometheus entre em loop de falha (*crash*) quando a API externa do Mekano ainda não estiver implantada em produção, garanta que a variável `MEKANO_API_METRICS_URL` utilize um valor de *fallback* seguro caso esteja vazia (no arquivo `variables_components.tf` / `prometheus.tf`):

```hcl
value = var.api_metrics_url != "" ? var.api_metrics_url : "http://disabled.internal/metrics"
```

## Passo 10: Acesso público ao Grafana via ALB

Após o CD concluir, acesse a interface do Grafana pelo Load Balancer:

1. No console da AWS, navegue até **EC2** → **Load Balancers**.
2. Selecione o ALB criado pelo projeto (`alb-observability`).
3. Na aba **Details**, copie o campo **DNS name** (ex.: `alb-observability-859421927.us-east-2.elb.amazonaws.com`).
4. No navegador, acesse usando estritamente o protocolo **`http://`** (o listener atual opera na porta 80 em HTTP puro; evite que o navegador force o `https://`):

```text
http://alb-observability-859421927.us-east-2.elb.amazonaws.com
```

---

## Acompanhamento na console (opcional)

Após o apply, observe na console da AWS:

- **S3** — bucket de state;
- **DynamoDB** — tabela de lock;
- **VPC** — rede criada;
- **ECR** — 4 repositórios (vazios antes do CD);
- **ECS** — cluster + 4 serviços;
- **EC2 → Load Balancers** — ALB;
- **IAM → Identity providers** — OIDC do GitHub;
- **IAM → Roles** — `GitHubActionsTerraformRole` (criado pelo bootstrap).

## Desprovisionamento (parar os custos recorrentes)

Para interromper os gastos com a stack (ALB, NAT Gateway, ECS etc.) não é preciso rodar Terraform localmente — o próprio GitHub Actions destrói a infraestrutura principal:

1. GitHub → **Actions** → **Terraform - Observability** → **Run workflow** (branch **`main`** — obrigatório, a trust policy do OIDC só aceita `main`).
2. No formulário de disparo:
   - **action**: selecione **`destroy`** no dropdown (o padrão é `plan`);
   - **confirm**: digite exatamente **`destroy`** (sem esse texto, a etapa "Guard" aborta o run antes de tocar em qualquer recurso).
3. Clique em **Run workflow**. O job executa `terraform destroy -auto-approve` — a confirmação é o texto digitado no formulário, não um prompt interativo no terminal.

**O que o destroy remove** (todos os principais custos): ALB e target groups, cluster e serviços ECS, repositórios ECR (com `force_delete = true` em `terraform/ecr.tf`, imagens já enviadas não travam a remoção), NAT Gateway e Elastic IP, VPC/subnets/security groups e a execution role das tasks ECS. O role `GitHubActionsTerraformRole` **não** é removido — ele vive no bootstrap.

**O que não é removido (sobra do bootstrap):** o bucket S3 de state, a tabela DynamoDB de lock e o role `GitHubActionsTerraformRole` foram criados pelo projeto separado em `terraform/bootstrap/` e **não** entram no destroy principal. O role precisa sobreviver para que o próprio `terraform.yml` consiga autenticar em runs futuros. Bucket e tabela custam centavos por mês; para zerar tudo:

```powershell
cd terraform\bootstrap
terraform destroy
```

> **Atenção:** só apague o bootstrap depois que o destroy principal concluir com sucesso. Eliminar o bucket de state com a stack ainda no ar deixa os recursos "órfãos" (sem state) e exige limpeza manual — veja `terraform/docs/TEARDOWN-LEGACY.md`.

### Reativação futura

Se você mantiver o bucket de state (destruindo apenas a infraestrutura principal), a reativação segue a mesma ordem do primeiro run:

1. Verifique se as credenciais locais continuam válidas (passo 3.3).
2. Rode o `terraform.yml` com `action=apply` — recria ECR, cluster/serviços ECS, ALB etc. (os serviços ficam pendentes até as imagens existirem, como no passo 5).
3. Rode o `cd.yml` (**CD - Observability**) — builda e envia as imagens ao ECR e força o novo deployment dos serviços, resolvendo a pendência (o CD pressupõe ECR e ECS já criados, por isso o apply vem antes).

Se você apagou o bootstrap também, refaça antes os passos 4 e 5 (novo bucket, novo `backend.hcl` e role recriado pelo próprio bootstrap).

Para mais detalhes, inclusive ordem de destruição e pontos de atenção (ex.: ENIs presas nas subnets), consulte a seção Destroy do `terraform/README.md` e o guia `terraform/docs/TEARDOWN-LEGACY.md` (limpeza de recursos fora do state).
