FROM grafana/alloy:v1.19.2

# Gateway de ingestão de logs usado no ECS (Fargate): recebe push de agentes
# remotos e encaminha para o Loki interno. A versão local (docker-compose)
# usa config.alloy via bind mount e continua coletando pelo docker.sock.
COPY config.gateway.alloy /etc/alloy/config.alloy
