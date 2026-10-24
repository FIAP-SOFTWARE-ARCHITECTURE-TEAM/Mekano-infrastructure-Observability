# Guia de Provisionamento e Deploy da Stack de Observabilidade na AWS

Este documento detalha o passo a passo completo para configurar, provisionar a infraestrutura via Terraform, configurar o ambiente no GitHub Actions e realizar o deploy da stack de monitoramento na AWS.

---

## Passo 1: Configuração das Credenciais AWS Locais (AWS CLI)
Para que sua máquina e o Terraform possam interagir com a sua conta AWS através do usuário administrador:

1. **Acessar o AWS Console para Criar a API Key do IAM:**
   - Acesse o console da AWS e navegue até **IAM** → **Users** → `giovanni-admin` (ou seu usuário de administração).
   - Clique na aba **Security credentials** e role até a seção **API keys**.
   - Clique em **Create access key**.
   - Selecione o caso de uso **Command Line Interface (CLI)** e clique em **Next**.
   - Insira uma descrição opcional (ex: `terraform-local-cli`) e clique em **Create access key**.
   - **Importante:** Copie o **Access key ID** e a **Secret access key** imediatamente (ou baixe o arquivo `.csv`), pois a chave secreta não será exibida novamente.

2. **Configurar a AWS CLI no Terminal:**
   Abra o seu terminal PowerShell e execute o comando de configuração:
   ```powershell
   aws configure
   ```
   - Insira o seu **Access Key ID**.
   - Insira a sua **Secret Access Key**.
   - Defina a região padrão como **`us-east-2`**.
   - Pressione *Enter* para deixar o formato de saída em branco.

3. **Confirmar a Autenticação:**
   Execute o comando abaixo para validar se a sessão está ativa com o usuário correto:
   ```powershell
   aws sts get-caller-identity
   ```
   - *Critério de sucesso:* O retorno deve exibir o ARN do usuário `giovanni-admin`.

---

## Passo 2: Bootstrap do Backend Remoto (S3 + DynamoDB)
Como o Terraform precisa armazenar o arquivo de estado (*state*) de forma remota e segura, subimos primeiro os recursos de suporte na pasta `bootstrap`.

1. **Executar o apply do Bootstrap:**
   - Navegue até a pasta de bootstrap:
     ```powershell
     cd terraform\bootstrap
     ```
   - Copie o arquivo de exemplo de variáveis:
     ```powershell
     Copy-Item terraform.tfvars.example terraform.tfvars
     ```
   - Edite o arquivo `terraform.tfvars` definindo um nome de bucket exclusivo globalmente (ex: `state_bucket_name = "observability-stack-tfstate-giovanni"`).
   - Inicialize e aplique o Terraform do bootstrap:
     ```powershell
     terraform init
     terraform apply
     ```
   - Confirme digitando `yes`.

2. **Atualizar o `backend.hcl`:**
   - Após a conclusão, execute o comando para visualizar os parâmetros do backend remoto:
     ```powershell
     terraform output backend_config
     ```
   - Copie a saída gerada e substitua **todo o conteúdo** do arquivo `terraform/backend.hcl` (localizado na pasta raiz do Terraform) com esses dados.

---

## Passo 3: Provisionamento da Infraestrutura Principal
Com o backend configurado, subimos a infraestrutura completa (VPC, subnets, ECR, ECS Cluster, ALB e Security Groups).

1. **Inicializar e aplicar o Terraform principal:**
   - Retorne à pasta raiz do Terraform:
     ```powershell
     cd ..
     ```
   - Copie o arquivo de variáveis da infraestrutura:
     ```powershell
     Copy-Item terraform.tfvars.example terraform.tfvars
     ```
   - Inicialize o Terraform conectando ao backend remoto do S3:
     ```powershell
     terraform init -backend-config="backend.hcl"
     ```
   - Gere o plano de execução e aplique:
     ```powershell
     terraform plan
     terraform apply
     ```

2. **Tratamento de Exceções (Importação de Logs):**
   - Se houver conflito de CloudWatch Logs pré-existentes durante o apply (`ResourceAlreadyExistsException`), importe-os para o gerenciamento do Terraform:
     ```powershell
     terraform import aws_cloudwatch_log_group.alloy "/ecs/alloy-task"
     terraform import aws_cloudwatch_log_group.loki "/ecs/loki-task"
     terraform import aws_cloudwatch_log_group.prometheus "/ecs/prometheus-task"
     ```

---

## Passo 4: Configuração da IAM Role do Terraform no GitHub
Para permitir que o GitHub Actions execute o Terraform de forma automatizada via OIDC:

1. **Capturar o ARN da Role:**
   Na pasta `terraform`, execute:
   ```powershell
   terraform output terraform_role_arn
   ```

2. **Cadastrar o Secret no GitHub:**
   - Acesse o seu repositório no GitHub (`brasilgiovanni/observability-stack-opensource`).
   - Vá em **Settings** → **Secrets and variables** → **Actions**.
   - Clique em **New repository secret**.
   - Nomeie o secret como **`AWS_TERRAFORM_ROLE_TO_ASSUME`**.
   - Cole o ARN obtido no comando anterior e salve.

---

## Passo 5: Deploy das Imagens (CD - Observability)
Para realizar o build local das imagens (Grafana, Prometheus, Loki e Alloy) e enviá-las para os repositórios do ECR:

1. **Disparar o CD manualmente no GitHub Actions:**
   - No GitHub, acesse a aba **Actions**.
   - Na barra lateral esquerda, clique no workflow **CD - Observability** (`cd.yml`).
   - Clique em **Run workflow**, selecione a branch **`main`** e clique no botão verde **Run workflow**.

---

## Passo 6: Ajuste Preventivo do Prometheus (Variáveis vazias)
Para evitar que o container do Prometheus entre em loop de falha (*crash*) quando a API externa do Mekano ainda não estiver implantada em produção:

- No arquivo de definição da task ou variáveis (`variables_components.tf` / `prometheus.tf`), garantimos que a variável `MEKANO_API_METRICS_URL` utilize um valor de *fallback* seguro caso esteja vazia:
  ```hcl
  value = var.api_metrics_url != "" ? var.api_metrics_url : "http://disabled.internal/metrics"
  ```

---

## Passo 7: Acesso Público ao Grafana via ALB
Para acessar a interface do Grafana através do Load Balancer:

1. **Obter o DNS Name do ALB no AWS Console:**
   - Acesse o console da AWS e navegue até **EC2** → **Load Balancers**.
   - Selecione o ALB criado pelo projeto (`alb-observability`).
   - Na aba **Details**, copie o campo **DNS name** (ex: `alb-observability-859421927.us-east-2.elb.amazonaws.com`).

2. **Acessar via HTTP no Navegador:**
   - Abra o seu navegador e cole o DNS copiado utilizando estritamente o protocolo **`http://`** (evite que o navegador force o `https://`, pois o listener atual opera na porta 80 em HTTP puro):
     ```text
     http://alb-observability-859421927.us-east-2.elb.amazonaws.com
     ```