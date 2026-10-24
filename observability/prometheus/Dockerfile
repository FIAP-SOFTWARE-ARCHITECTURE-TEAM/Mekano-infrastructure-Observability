FROM prom/prometheus:v3.13.3

# Gera /etc/prometheus/prometheus.yml na subida do container a partir da
# variável MEKANO_API_METRICS_URL (ver docker-entrypoint.sh). O entrypoint é
# invocado via /bin/sh porque a imagem base (busybox) roda como `nobody`.
COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh

ENTRYPOINT ["/bin/sh", "/usr/local/bin/docker-entrypoint.sh"]
