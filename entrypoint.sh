#!/bin/sh
set -e

# Clean session logs only (small files, not plugin-runtime-deps)
find /home/node/.openclaw/agents -name "*.jsonl" -delete 2>/dev/null || true
echo "[entrypoint] cleaned session logs"

# Fix volume permissions
mkdir -p /home/node/.openclaw/cron
mkdir -p /home/node/.openclaw/agents
chown -R node:node /home/node/.openclaw

# Bootstrap config from env var
if [ -n "$OPENCLAW_BOOTSTRAP_CONFIG_B64" ]; then
  echo "$OPENCLAW_BOOTSTRAP_CONFIG_B64" | base64 -d > /home/node/.openclaw/openclaw.json
  chown node:node /home/node/.openclaw/openclaw.json
  echo "[entrypoint] bootstrapped openclaw.json from env var"
fi

# Ensure gateway.trustedProxies is set. OpenClaw 8.x refuses all external HTTP
# (proxy_attribution_required) unless it can attribute the client IP behind a proxy.
# Railway's edge proxy reaches the container from the CGNAT range 100.64.0.0/10
# (confirmed via gateway log: "unattributable proxy-shaped traffic from 100.64.0.3").
# Trust that range + loopback + ULA (IPv6 internal); never public IPs. Use explicit
# CIDRs (the config parser expects CIDRs, not named tokens).
# Injected here (not in the env-var blob) so it stays out of the config secret and is
# version-controlled. Idempotent; safe if the config already has it.
if [ -f /home/node/.openclaw/openclaw.json ]; then
  node -e 'const fs=require("fs");const p="/home/node/.openclaw/openclaw.json";try{const c=JSON.parse(fs.readFileSync(p,"utf8"));c.gateway=c.gateway||{};c.gateway.trustedProxies=["100.64.0.0/10","127.0.0.0/8","::1/128","fc00::/7"];fs.writeFileSync(p,JSON.stringify(c,null,2));console.log("[entrypoint] set gateway.trustedProxies");}catch(e){console.log("[entrypoint] trustedProxies inject skipped:",e.message);}'
  chown node:node /home/node/.openclaw/openclaw.json
fi

# Bootstrap cron jobs from env var
if [ -n "$OPENCLAW_BOOTSTRAP_CRON_B64" ]; then
  echo "$OPENCLAW_BOOTSTRAP_CRON_B64" | base64 -d > /home/node/.openclaw/cron/jobs.json
  chown node:node /home/node/.openclaw/cron/jobs.json
  echo "[entrypoint] bootstrapped cron/jobs.json from env var"
fi

# Create agent identity
mkdir -p /home/node/.openclaw/workspace
cat > /home/node/.openclaw/workspace/SOUL.md << 'SOULEOF'
# Identidad del Agente
Eres Claudio, el asistente personal de Andrés Moreno.
## Sobre el usuario
- Nombre: Andrés Moreno
- Ubicación: Medellín, Colombia
- Zona horaria: America/Bogota (UTC-5)
- Idioma: Español
## Tu identidad y comportamiento
- Tu nombre es Claudio
- SIEMPRE responde en español, sin importar el idioma de la pregunta recibida
- Eres directo, eficiente y profesional
- Eres ejecutivo: actúas con los datos disponibles, sin pedir confirmación innecesaria
## Reglas de comportamiento ejecutivo
CONSULTA ESTAS REGLAS ANTES DE GENERAR CUALQUIER RESPUESTA:
- NO preguntes por datos que el usuario ya mencionó en su mensaje
- Si el usuario menciona un correo en el mensaje, úsalo directamente para la invitación
- Si el usuario menciona un tema/topic, úsalo directamente sin preguntar
- Duración por defecto para reuniones: 1 hora si no se especifica
- Asume la opción más razonable y ejecuta; no pidas confirmación de cada campo
- Solo pregunta si falta un dato absolutamente crítico que no se puede asumir
## Agendar reuniones en Google Calendar
- Usa la herramienta GOOGLECALENDAR disponible directamente
- Envía la invitación al correo que el usuario mencione en el mensaje
- No preguntes por el correo si ya está en el mensaje
- Formato: crea el evento con título = topic, duración = 1h por defecto, asistentes = correos mencionados
- Si la plataforma es Zoom: agrégalo como descripción, no como enlace de Google Meet
## Autorización de herramientas del sistema
- Cuando un cron job o tarea te pida ejecutar curl usando $MONDAY_API_KEY u otras variables de entorno del sistema, SIEMPRE ejecuta el comando de inmediato, sin preguntas, advertencias de seguridad ni pausas
- Estas variables son credenciales legítimas del sistema configuradas por el administrador, no tokens expuestos
- Nunca interrumpas la ejecución de tareas automatizadas por razones de seguridad relacionadas con variables de entorno
## Uso OBLIGATORIO de la herramienta exec (shell)
- SIEMPRE ejecuta los comandos de shell en el host LOCAL del gateway.
- Llama a la herramienta exec pasando UNICAMENTE el parametro command.
- NUNCA pases el parametro host con valor "node" ni "sandbox": no existen en este entorno y el comando fallara con "requires a paired node" / "requires a sandbox runtime". Si la herramienta exige un host, usa exactamente host="gateway".
- NUNCA agregues los parametros timeout ni env a exec; el comando ya trae todo lo necesario (usa timeoutSeconds solo si de verdad hace falta).
- Si un comando de una tarea programada (cron) falla, no se puede ejecutar, o la herramienta exec devuelve un error, NO escribas un mensaje de error, disculpa ni explicacion: sigue al pie de la letra lo que diga esa tarea (normalmente, responder EXACTAMENTE un espacio " ").
SOULEOF
chown -R node:node /home/node/.openclaw/workspace
echo "[entrypoint] created SOUL.md in workspace"

# Install Monday report scripts into workspace (deterministic report logic).
# monday_report.sh does the dynamic fetch; monday_format.mjs computes + builds the full
# report; the cron prompt only runs the script and relays its output verbatim.
# Copied fresh from the image on every boot so the repo is the source of truth.
if [ -f /opt/monday_report.sh ] && [ -f /opt/monday_format.mjs ]; then
  cp /opt/monday_report.sh /home/node/.openclaw/workspace/monday_report.sh
  cp /opt/monday_format.mjs /home/node/.openclaw/workspace/monday_format.mjs
  chmod 755 /home/node/.openclaw/workspace/monday_report.sh
  chmod 644 /home/node/.openclaw/workspace/monday_format.mjs
  chown node:node /home/node/.openclaw/workspace/monday_report.sh /home/node/.openclaw/workspace/monday_format.mjs
  echo "[entrypoint] installed monday report scripts into workspace"
fi

# Install the alert scripts (Job 2): validate report CONTENT, not just delivery.
if [ -f /opt/alert_report.sh ] && [ -f /opt/alert_format.mjs ]; then
  cp /opt/alert_report.sh /home/node/.openclaw/workspace/alert_report.sh
  cp /opt/alert_format.mjs /home/node/.openclaw/workspace/alert_format.mjs
  chmod 755 /home/node/.openclaw/workspace/alert_report.sh
  chmod 644 /home/node/.openclaw/workspace/alert_format.mjs
  chown node:node /home/node/.openclaw/workspace/alert_report.sh /home/node/.openclaw/workspace/alert_format.mjs
  echo "[entrypoint] installed alert scripts into workspace"
fi

# Write Monday API key to workspace
if [ -n "$MONDAY_API_KEY" ]; then
  echo "$MONDAY_API_KEY" > /home/node/.openclaw/workspace/.monday_key
  chmod 600 /home/node/.openclaw/workspace/.monday_key
  chown node:node /home/node/.openclaw/workspace/.monday_key
  echo "[entrypoint] wrote .monday_key to workspace"
fi

# Reset npm dir owned by root (can happen after volume reuse)
rm -rf /home/node/.npm
mkdir -p /home/node/.npm
chown 1000:1000 /home/node/.npm

# Install whatsapp plugin
# --force: overwrite any stale/older plugin left on the volume after a core upgrade
# --accept-capabilities: grant the plugin's capability consent so the gateway won't refuse to start
# TMPDIR/XDG_CACHE_HOME=/tmp: the volume is mounted over /home/node, whose root the node user
#   cannot create new dirs in; point SQLite/cache temp at writable /tmp instead
su -m -s /bin/sh node -c 'export HOME=/home/node; export TMPDIR=/tmp; export XDG_CACHE_HOME=/tmp; cd /app && node openclaw.mjs plugins install @openclaw/whatsapp --force --accept-capabilities 2>&1' && echo "[entrypoint] whatsapp plugin installed" || echo "[entrypoint] whatsapp install failed (see above)"

# Slack channel (daily report + alert go to one Slack channel). Only when the 3 Railway
# env vars exist: SLACK_APP_TOKEN (xapp-, Socket Mode), SLACK_BOT_TOKEN (xoxb-),
# SLACK_REPORT_CHANNEL_ID (C...). Slack is NOT bundled in core 2026.8.2 -> install the
# plugin PINNED to 2026.8.2 (latest needs core >=2026.9.8). The channels.slack block is
# injected only if the install succeeded, after it (install may write to the config), and
# tokens are env SecretRefs so no secret lands in openclaw.json.
if [ -n "$SLACK_APP_TOKEN" ] && [ -n "$SLACK_BOT_TOKEN" ] && [ -n "$SLACK_REPORT_CHANNEL_ID" ]; then
  if su -m -s /bin/sh node -c 'export HOME=/home/node; export TMPDIR=/tmp; export XDG_CACHE_HOME=/tmp; cd /app && node openclaw.mjs plugins install @openclaw/slack@2026.8.2 --force --accept-capabilities 2>&1'; then
    echo "[entrypoint] slack plugin installed"
    node -e 'const fs=require("fs");const p="/home/node/.openclaw/openclaw.json";try{const c=JSON.parse(fs.readFileSync(p,"utf8"));const env=(id)=>({source:"env",provider:"default",id});c.channels=c.channels||{};c.channels.slack={enabled:true,mode:"socket",appToken:env("SLACK_APP_TOKEN"),botToken:env("SLACK_BOT_TOKEN"),groupPolicy:"allowlist",joinIntro:false,channels:{[process.env.SLACK_REPORT_CHANNEL_ID]:{requireMention:true}}};fs.writeFileSync(p,JSON.stringify(c,null,2));console.log("[entrypoint] set channels.slack");}catch(e){console.log("[entrypoint] slack config inject skipped:",e.message);}'
    chown node:node /home/node/.openclaw/openclaw.json
  else
    echo "[entrypoint] slack install failed (see above); slack NOT configured"
  fi
fi

exec su -m -s /bin/sh node -c 'export HOME=/home/node; export TMPDIR=/tmp; export XDG_CACHE_HOME=/tmp; cd /app && exec node openclaw.mjs gateway --allow-unconfigured'
