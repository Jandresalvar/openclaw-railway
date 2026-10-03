#!/bin/sh
# Alerta diaria (Job 2 -> Jesús). Valida el CONTENIDO del ultimo run de cada reporte
# (no solo la entrega) + salud de Monday. Imprime el mensaje de alerta ya listo; el
# prompt del cron solo lo relaya verbatim. Toda la logica es deterministica (aqui + mjs).
export HOME=/home/node TMPDIR=/tmp XDG_CACHE_HOME=/tmp
cd /app
DIR=$(dirname "$0")
BOARD=18431657320

# Salud de Monday: el board real responde y el token es valido (no "errors")
MRESP=$(curl -s -X POST https://api.monday.com/v2 -H "Authorization: $MONDAY_API_KEY" -H "Content-Type: application/json" -d "{\"query\": \"{ boards(ids: [$BOARD]) { id } }\"}")
if printf '%s' "$MRESP" | grep -q "$BOARD" && ! printf '%s' "$MRESP" | grep -q '"errors"'; then
  MONDAY=OK
else
  MONDAY=FAIL
fi

# Ultimo run de cada reporte (lectura, sin token). Job1=Andrés, Job3=Esteban.
A=$(node openclaw.mjs cron runs --id monday-daily-report-001 --limit 1 --json 2>/dev/null)
E=$(node openclaw.mjs cron runs --id 4888fd79-998b-4989-8321-b26168892f5e --limit 1 --json 2>/dev/null)

MONDAY="$MONDAY" ANDRES_RUNS="$A" ESTEBAN_RUNS="$E" node "$DIR/alert_format.mjs"
