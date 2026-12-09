#!/usr/bin/env bash
# Observador HTTP independiente de las instancias: consulta /api/check del ALB
# cada INTERVAL segundos y guarda una línea CSV por muestra (incluidos errores).
# Uso: scripts/observe_http.sh <url_alb> <etiqueta> [intervalo=2] [timeout=5]
set -uo pipefail

URL="${1:?url del ALB}"
TAG="${2:?etiqueta del ensayo}"
INTERVAL="${3:-2}"
TIMEOUT="${4:-5}"
mkdir -p logs
OUT="logs/http_${TAG}_$(date -u +%Y%m%dT%H%M%SZ).csv"
echo "utc,http_code,curl_exit,latency_s,instance_id,functional,app_version,build" > "$OUT"
echo "Escribiendo $OUT (Ctrl+C para terminar)" >&2

while true; do
  TS=$(date -u +%FT%T.%3NZ)
  # Hace una petición sin cookie (sin afinidad) y separa cuerpo, código y latencia
  RESP=$(curl -sS --max-time "$TIMEOUT" -w '\n%{http_code} %{time_total}' "$URL/api/check" 2>/dev/null)
  RC=$?
  META=$(tail -n1 <<<"$RESP")
  BODY=$(sed '$d' <<<"$RESP")
  CODE=${META%% *}; LAT=${META##* }
  # Extrae campos del JSON con Python estándar (vacío si la respuesta no es JSON)
  FIELDS=$(python3 -I -c '
import json,sys
try:
    d=json.loads(sys.stdin.read()); i=d.get("identity",{})
    print(",".join(str(x) for x in (i.get("instance_id",""),d.get("functional",""),d.get("app_version",""),d.get("build",""))))
except Exception:
    print(",,,")' <<<"$BODY")
  echo "$TS,${CODE:-000},$RC,${LAT:-},$FIELDS" >> "$OUT"
  sleep "$INTERVAL"
done
