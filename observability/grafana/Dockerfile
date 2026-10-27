FROM grafana/grafana:13.2.2

# Configura o Grafana para aceitar conexões externas
ENV GF_SERVER_HTTP_ADDR=""
ENV GF_SERVER_HTTP_PORT="3000"

# Copia os dashboards para o diretório padrão
COPY dashboards /var/lib/grafana/dashboards

# Cria as pastas de provisionamento e copia os arquivos para os locais corretos exigidos pelo Grafana
RUN mkdir -p /etc/grafana/provisioning/dashboards /etc/grafana/provisioning/datasources /etc/grafana/provisioning/alerting
COPY provisioning/dashboards.yml /etc/grafana/provisioning/dashboards/dashboards.yml
COPY provisioning/datasource.yml /etc/grafana/provisioning/datasources/datasource.yml
COPY provisioning/alerts/alerting.yml /etc/grafana/provisioning/alerting/alerting.yml
COPY provisioning/alerts/contact-points.yml /etc/grafana/provisioning/alerting/contact-points.yml
COPY provisioning/alerts/policies.yml /etc/grafana/provisioning/alerting/policies.yml