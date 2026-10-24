# Teardown da infraestrutura legada (manual)

Este documento descreve como **remover manualmente** recursos criados fora do
Terraform (console/CLI), antes do primeiro `terraform apply`.

> **Por que manual?** `terraform destroy` remove apenas o que está no *state*.
> Recursos criados manualmente não estão no state, então o `destroy` os ignora.
> Se eles tiverem os mesmos nomes dos recursos do Terraform (cluster, ECR, ALB,
> VPC...), o `apply` falhará com `already exists`.

> **Atenção:** **não** delete o Identity Provider OIDC
> (`token.actions.githubusercontent.com`) nem os roles IAM do GitHub Actions já
> usados pelo `cd.yml`. Eles são referenciados pelo Terraform e usados pelo CI.

Região usada nos exemplos: `us-east-2`.

---

## 0. Descobrir o que existe

```bash
export AWS_REGION=us-east-2

aws ecs list-clusters
# descubra o nome/ARN do serviço do Grafana (no console aparece com sufixo aleatório)
aws ecs list-services --cluster observability-cluster

aws elbv2 describe-load-balancers --names alb-observability
aws elbv2 describe-target-groups --names tg-grafana
aws ecr describe-repositories --query "repositories[].repositoryName"

aws ec2 describe-vpcs --filters "Name=tag:Name,Values=project-vpc" --query "Vpcs[].VpcId"
aws ec2 describe-nat-gateways --filter "Name=state,Values=available"
aws ec2 describe-addresses
aws ec2 describe-internet-gateways
```

Guarde os IDs retornados (VPC, subnets, NAT, EIP, IGW, etc.) para os passos abaixo.

Vários comandos abaixo usam `$VPC_ID`. Defina-o uma única vez no início da
sessão do CloudShell:

```bash
export VPC_ID=$(aws ec2 describe-vpcs \
  --filters "Name=tag:Name,Values=project-vpc" \
  --query "Vpcs[0].VpcId" --output text)
echo "VPC_ID=$VPC_ID"
```

> **Observação — erro `InvalidParameterValue ... vpc-id`:**
> Se algum comando (ex.: o da seção 9) falhar com
> `An error occurred (InvalidParameterValue) when calling the DescribeSecurityGroups operation: vpc-id`
> e aparecer `vpc-id` vazio (com espaço antes da mensagem), a **variável `$VPC_ID`
> está vazia**. O filtro vira `Name=vpc-id,Values=` e o AWS rejeita.
>
> **Causa:** o AWS CloudShell **descarta as variáveis de ambiente** quando a sessão
> reinicia (após ~20 min ocioso ou ao abrir uma nova sessão), então o `export` feito
> anteriormente se perde.
>
> **Solução:** reexecute o bloco `export VPC_ID=...` acima e confira com `echo`:
>
> ```bash
> export VPC_ID=$(aws ec2 describe-vpcs \
>   --filters "Name=tag:Name,Values=project-vpc" \
>   --query "Vpcs[0].VpcId" --output text)
> echo "VPC_ID=[$VPC_ID]"   # se sair vazio, a tag não é 'project-vpc'
> ```
>
> Se `echo` sair vazio, a VPC tem outra tag de nome — liste e escolha na mão:
>
> ```bash
> aws ec2 describe-vpcs \
>   --query "Vpcs[].[VpcId,IsDefault,Tags[?Key=='Name'].Value|[0]]" --output table
> export VPC_ID=vpc-xxxxxxxx   # troque pelo id correto
> ```
>
> Depois repita o comando que falhou.

---

## 1. Serviço ECS (liberar ENIs)

O serviço precisa ser encerrado para liberar as ENIs das tasks Fargate.

```bash
# 1.1 escalar para zero
aws ecs update-service \
  --cluster observability-cluster \
  --service grafana-task-service-9y8sbtct \
  --desired-count 0

# 1.2 aguardar as tasks pararem
aws ecs wait services-stable \
  --cluster observability-cluster \
  --services grafana-task-service-9y8sbtct

# (opcional) confirmar que não há tasks rodando
aws ecs list-tasks --cluster observability-cluster --service-name grafana-task-service-9y8sbtct

# 1.3 deletar o serviço (force para ignorar o agendador)
aws ecs delete-service \
  --cluster observability-cluster \
  --service grafana-task-service-9y8sbtct \
  --force
```

## 2. Cluster ECS

```bash
aws ecs delete-cluster --cluster observability-cluster
```

## 3. Application Load Balancer e Target Group

O ALB deve sair antes do target group (o listener referencia o TG).

```bash
# 3.1 listener (deletar o ALB já remove os listeners; ainda assim, é seguro listar)
aws elbv2 describe-listeners \
  --load-balancer-arn $(aws elbv2 describe-load-balancers \
    --names alb-observability --query "LoadBalancers[0].LoadBalancerArn" --output text)

# 3.2 deletar o ALB
aws elbv2 delete-load-balancer \
  --load-balancer-arn $(aws elbv2 describe-load-balancers \
    --names alb-observability --query "LoadBalancers[0].LoadBalancerArn" --output text)

# 3.3 aguardar e deletar o target group
aws elbv2 wait load-balancers-deleted \
  --load-balancer-arns $(aws elbv2 describe-load-balancers \
    --names alb-observability --query "LoadBalancers[0].LoadBalancerArn" --output text) || true

aws elbv2 delete-target-group \
  --target-group-arn $(aws elbv2 describe-target-groups \
    --names tg-grafana --query "TargetGroups[0].TargetGroupArn" --output text)
```

## 4. Repositórios ECR

`--force` apaga o repositório mesmo contendo imagens.

```bash
for repo in grafana prometheus loki alloy; do
  aws ecr delete-repository \
    --repository-name mekano-observability/$repo \
    --force
done
```

## 5. NAT Gateway e Elastic IP

```bash
NAT_ID=$(aws ec2 describe-nat-gateways \
  --filter "Name=state,Values=available" \
  --query "NatGateways[0].NatGatewayId" --output text)

aws ec2 delete-nat-gateway --nat-gateway-id $NAT_ID

# aguardar a remoção
aws ec2 wait nat-gateway-deleted --nat-gateway-ids $NAT_ID

# liberar o EIP associado (descubra o AllocationId)
ALLOC_ID=$(aws ec2 describe-addresses \
  --query "Addresses[?AssociationId==null].AllocationId" --output text)
[ -n "$ALLOC_ID" ] && aws ec2 release-address --allocation-id $ALLOC_ID
```

## 6. Internet Gateway

```bash
VPC_ID=$(aws ec2 describe-vpcs \
  --filters "Name=tag:Name,Values=project-vpc" \
  --query "Vpcs[0].VpcId" --output text)

IGW_ID=$(aws ec2 describe-internet-gateways \
  --filters "Name=attachment.vpc-id,Values=$VPC_ID" \
  --query "InternetGateways[0].InternetGatewayId" --output text)

aws ec2 detach-internet-gateway --internet-gateway-id $IGW_ID --vpc-id $VPC_ID
aws ec2 delete-internet-gateway --internet-gateway-id $IGW_ID
```

## 7. Route tables (não principais)

Uma route table **principal (main)** não pode ser dissociada nem deletada — ela
será removida junto com a VPC (passo 10). As demais precisam ser
**dissociadas (de todas as subnets) e depois deletadas**.

### 7.1 Identificar quais são main (`true` / `false`)

```bash
# Primeiro, garanta que a variável está definida (veja a seção 0):
# export VPC_ID=$(aws ec2 describe-vpcs \
#   --filters "Name=tag:Name,Values=project-vpc" \
#   --query "Vpcs[0].VpcId" --output text)

aws ec2 describe-route-tables \
  --filters "Name=vpc-id,Values=$VPC_ID" \
  --query 'RouteTables[*].{RTB:RouteTableId, Main:Associations[0].Main, Subnets:Associations[*].SubnetId, Assocs:Associations[*].RouteTableAssociationId}' \
  --output json | jq -r '.[] | "\(.RTB)  main=\(.Main)  subnets=\(.Subnets | join(","))  assocs=\(.Assocs | join(","))"'
```

Exemplo de saída:

```
rtb-009ea08fcbfb8542e  main=true   subnets=  assocs=
rtb-0e8d6f5b6c1fb68df  main=false  subnets=subnet-0aaa,subnet-0bbb  assocs=rtbassoc-111,rtbassoc-222
rtb-0950e2c52ccb5531e  main=false  subnets=subnet-0ccc  assocs=rtbassoc-333
rtb-0077ae7d0d4dada86  main=false  subnets=subnet-0ddd  assocs=rtbassoc-444
```

- `main=true` → **ignora** (a principal).
- `main=false` → precisa ser dissociada e deletada.

> Sem `jq`? Use `--output table` no lugar do `--output json | jq -r ...`.

### 7.2 Por ID — dissociar e depois deletar uma route table específica

Repita para cada uma que tiver `main=false`, usando o `AssociationId` obtido no
7.1 (se houver mais de um, repita o `disassociate` para **todos**):

```bash
# 2a) ver as associações daquela route table específica
aws ec2 describe-route-tables --route-table-ids rtb-0e8d6f5b6c1fb68df \
  --query 'RouteTables[0].Associations' --output table

# 2b) dissociar (uma vez por AssociationId)
aws ec2 disassociate-route-table --association-id rtbassoc-111
aws ec2 disassociate-route-table --association-id rtbassoc-222

# 2c) deletar só depois de todas as associações removidas
aws ec2 delete-route-table --route-table-id rtb-0e8d6f5b6c1fb68df
```

### 7.3 Automático — dissociar e deletar todas que NÃO são main

Cobre **todas** as associações (inclusive route tables com mais de uma subnet) e
ignora automaticamente a principal. O operador `[]` no final do `--query` achata
a lista aninhada, garantindo um ID por linha:

```bash
# 3a) dissocia TODAS as associações que não são a principal
aws ec2 describe-route-tables \
  --filters "Name=vpc-id,Values=$VPC_ID" \
  --query 'RouteTables[*].Associations[?Main==`false`].RouteTableAssociationId[]' \
  --output text | tr '\t' '\n' | sed '/^$/d' | while read ASSOC_ID; do
    echo "Disassociando $ASSOC_ID"
    aws ec2 disassociate-route-table --association-id "$ASSOC_ID"
done

# 3b) deleta todas as route tables que não são a principal
aws ec2 describe-route-tables \
  --filters "Name=vpc-id,Values=$VPC_ID" \
  --query 'RouteTables[?Associations[0].Main==`false`].RouteTableId[]' \
  --output text | tr '\t' '\n' | sed '/^$/d' | while read RTB_ID; do
    echo "Deletando $RTB_ID"
    aws ec2 delete-route-table --route-table-id "$RTB_ID"
done
```

Confirme o resultado (só deve restar a principal):

```bash
aws ec2 describe-route-tables --filters "Name=vpc-id,Values=$VPC_ID" \
  --query 'RouteTables[*].{RTB:RouteTableId, Main:Associations[0].Main}' --output table
```

### Observações

- **Não** tente dissociar a associação principal (`Main: true`) — o AWS rejeita
  com `Cannot disassociate the main route table association`. Deixe-a para o
  `delete-vpc`.
- Se `delete-route-table` retornar `DependencyViolation`, ainda há associação de
  subnet pendente — volte ao 7.1/7.3. **Atenção ao `Associations[0]`** (usado no
  7.2 manual e no 7.3b): ele considera apenas a *primeira* associação de cada
  route table. Nesse cenário (route table sem associação nenhuma, por exemplo),
  use o caminho alternativo pelo id da principal:

  ```bash
  # id da route table principal
  MAIN_RTB=$(aws ec2 describe-route-tables --filters "Name=vpc-id,Values=$VPC_ID" \
    --query 'RouteTables[?Associations[0].Main==`true`].RouteTableId | [0]' --output text)

  # deleta todas as outras, uma a uma
  aws ec2 describe-route-tables --filters "Name=vpc-id,Values=$VPC_ID" \
    --query 'RouteTables[].RouteTableId' --output text | tr '\t' '\n' | sed '/^$/d' \
    | grep -v -x "$MAIN_RTB" | while read RTB_ID; do
      echo "Deletando $RTB_ID"
      aws ec2 delete-route-table --route-table-id "$RTB_ID"
  done
  ```

- Os comandos usam aspas simples para preservar `` `false` `` / `` `true` `` (literais
  booleanos do JMESPath). Em PowerShell escreva `\`false\`` com aspas duplas ou
  execute em bash (o CloudShell usa bash).
- Como o passo 5 já removeu o NAT Gateway, as rotas `0.0.0.0/0` das subnets
  privadas ficam em `blackhole` — isso **não** impede o delete das route tables.
- Motivo de exigir isso antes do `delete-vpc`: pela API/CLI (diferente do console)
  o `DeleteVpc` não remove route tables não-principais nem security groups
  não-default automaticamente; ele falha com `DependencyViolation`.

## 8. Subnets

```bash
aws ec2 describe-subnets --filters "Name=vpc-id,Values=$VPC_ID" \
  --query "Subnets[].SubnetId" --output text

# para cada subnet:
aws ec2 delete-subnet --subnet-id <SUBNET_ID>
```

## 9. Security groups

```bash
aws ec2 describe-security-groups --filters "Name=vpc-id,Values=$VPC_ID" \
  --query "SecurityGroups[?GroupName!='default'].[GroupId,GroupName]" --output text


aws ec2 delete-security-group --group-id <SG_ID>   # loadbalance-sg, ecs-grafana-sg
```

> Se der `DependencyViolation`, ainda há ENIs apontando para o SG. Confirme que
> as tasks Fargate e o ALB foram removidos.

## 10. VPC

```bash
aws ec2 delete-vpc --vpc-id $VPC_ID
```

### SE OCORRER ERRO DE DEPENDENCIA DA VPC

Como descobrir o que está travando (só leitura)
Rode na ordem, do mais provável ao menos provável. Qualquer um que retornar resultado é o culpado.

1. Route tables não-principais (suspeito nº 1):
aws ec2 describe-route-tables \
  --filters "Name=vpc-id,Values=$VPC_ID" \
  --query 'RouteTables[?Associations[0].Main==`false`].[RouteTableId,Associations[*].SubnetId]' \
  --output text
Se aparecer algo, é só aplicar a seção 7.3 do doc (dissociar + deletar). A principal pode ficar — ela some com a VPC.
2. Network interfaces (ENIs) sobrando:
aws ec2 describe-network-interfaces \
  --filters "Name=vpc-id,Values=$VPC_ID" \
  --query 'NetworkInterfaces[*].[NetworkInterfaceId,Status,InterfaceType,Description]' \
  --output text
3. Network ACLs não-default:
aws ec2 describe-network-acls \
  --filters "Name=vpc-id,Values=$VPC_ID" "Name=default,Values=false" \
  --query 'NetworkAcls[*].[NetworkAclId,IsDefault]' --output text
4. Internet Gateway ainda anexado:
aws ec2 describe-internet-gateways \
  --filters "Name=attachment.vpc-id,Values=$VPC_ID" \
  --query 'InternetGateways[*].[InternetGatewayId,Attachments]' --output text
5. NAT gateways ainda existentes:
aws ec2 describe-nat-gateways \
  --filter "Name=vpc-id,Values=$VPC_ID" \
  --query 'NatGateways[?State!=`deleted`].[NatGatewayId,State]' --output text
6. VPC endpoints:
aws ec2 describe-vpc-endpoints \
  --filters "Name=vpc-id,Values=$VPC_ID" \
  --query 'VpcEndpoints[*].[VpcEndpointId,State,ServiceName]' --output text
7. Load balancers:
aws elbv2 describe-load-balancers \
  --query "LoadBalancers[?VpcId=='$VPC_ID'].[LoadBalancerName,State.Code]" \
  --output text
8. Security groups (deve sobrar só o default):
aws ec2 describe-security-groups \
  --filters "Name=vpc-id,Values=$VPC_ID" \
  --query 'SecurityGroups[*].[GroupId,GroupName]' --output text
Atalho mais rápido
No console: EC2 → VPCs → selecione a VPC → Actions → Delete VPC. A caixa de diálogo lista todas as dependências que faltam (com links para cada recurso). É a forma mais direta de ver o que ainda está preso.

## 11. Log groups (opcional)

```bash
aws logs delete-log-group --log-group-name /ecs/grafana-task
```

---

## 12. TASK DEFINITION (ECS)

Inativar as task definitions Ativas (para poder deletar)

```bash
for fam in alloy-task grafana-task loki-task prometheus-task; do
  for td in $(aws ecs list-task-definitions --family-prefix "$fam" \
      --status ACTIVE --query 'taskDefinitionArns[]' --output text); do
    echo "Deregistering $td"
    aws ecs deregister-task-definition --task-definition "$td" >/dev/null
  done
done
```

Depois, deletar (opcional) as que ficaram INACTIVE:

```bash
for fam in alloy-task grafana-task loki-task prometheus-task; do
  for td in $(aws ecs list-task-definitions --family-prefix "$fam" \
      --status INACTIVE --query 'taskDefinitionArns[]' --output text); do
    echo "Deleting $td"
    aws ecs delete-task-definitions --task-definitions "$td" >/dev/null
  done
done
```

## O que NÃO deletar

- Identity Provider OIDC do GitHub (`token.actions.githubusercontent.com`).
- Roles IAM usados pelo CI/CD (ex.: o role referenciado por `AWS_ROLE_TO_ASSUME`).
- O bucket de state e a tabela de lock — só apague se for deixar de usar Terraform.

Depois do teardown, siga para o primeiro `terraform apply` descrito no
[`README.md`](../README.md).
