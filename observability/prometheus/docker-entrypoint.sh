#!/bin/sh
# Renderiza o prometheus.yml a partir de MEKANO_API_METRICS_URL e sobe o
# Prometheus. Formato aceito: [scheme://]host[:porta][/caminho]
# Exemplos:
#   https://api.exemplo.com/q/metrics
#   http://host.docker.internal:8080/q/metrics
#   api.exemplo.com
set -eu

CONF_DIR="/etc/prometheus"
CONF_FILE="${CONF_DIR}/prometheus.yml"
TMP_FILE="${CONF_DIR}/prometheus.yml.tmp"

url="${MEKANO_API_METRICS_URL:-}"

scheme=""
target=""
path=""

if [ -n "$url" ]; then
  case "$url" in
    *://*)
      scheme="${url%%://*}"
      rest="${url#*://}"
      ;;
    *)
      scheme="http"
      rest="$url"
      ;;
  esac

  case "$rest" in
    */*)
      target="${rest%%/*}"
      path="/${rest#*/}"
      ;;
    *)
      target="$rest"
      path="/"
      ;;
  esac
fi

{
  printf '%s\n' "global:"
  printf '%s\n' "  scrape_interval: 15s"
  printf '%s\n' ""
  printf '%s\n' "scrape_configs:"

  if [ -n "$target" ]; then
    printf '%s\n' "  - job_name: \"mekano-api\""
    printf '%s\n' "    scheme: \"${scheme}\""
    printf '%s\n' "    metrics_path: \"${path}\""
    printf '%s\n' "    static_configs:"
    printf '%s\n' "      - targets: [\"${target}\"]"
    printf '%s\n' "        labels:"
    printf '%s\n' "          application: \"mekano-api\""
  fi
} > "$TMP_FILE"

mv "$TMP_FILE" "$CONF_FILE"

if [ -n "$target" ]; then
  echo "[prometheus-entrypoint] scrape de ${scheme}://${target}${path}"
else
  echo "[prometheus-entrypoint] MEKANO_API_METRICS_URL nao definido: nenhum alvo de scrape configurado."
fi

echo "[prometheus-entrypoint] configuracao em ${CONF_FILE}:"
cat "$CONF_FILE"

exec /bin/prometheus "$@"
