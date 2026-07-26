#!/usr/bin/env bash
# Shared helpers sourced by setup.sh, switch.sh, status.sh and uninstall.sh.
# Not meant to be executed directly.

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="$REPO_DIR/.env"
TEXTFILE_DIR="${TEXTFILE_DIR:-/var/lib/prometheus/node-exporter}"
# Used by setup.sh and uninstall.sh after sourcing this file.
# shellcheck disable=SC2034
CRON_FILE="/etc/cron.d/sd-health-monitor"

# Use sudo only when not already root, so the scripts work both ways.
SUDO=""
if [[ "$(id -u)" -ne 0 ]]; then
  SUDO="sudo"
fi

info()  { echo -e "\033[1;34m==>\033[0m $*"; }
ok()    { echo -e "\033[1;32m ✓ \033[0m $*"; }
warn()  { echo -e "\033[1;33m ! \033[0m $*"; }
fail()  { echo -e "\033[1;31m ✗ \033[0m $*"; }

die() { fail "$*"; exit 1; }

load_env() {
  if [[ -f "$ENV_FILE" ]]; then
    set -a
    # shellcheck source=/dev/null
    source "$ENV_FILE"
    set +a
  fi
}

# save_env_var KEY VALUE — create or update KEY in .env without touching
# other lines, and keep .env private since it can hold credentials.
save_env_var() {
  local key="$1" value="$2"
  touch "$ENV_FILE"
  chmod 600 "$ENV_FILE"
  if grep -q "^${key}=" "$ENV_FILE"; then
    sed -i "s|^${key}=.*|${key}=\"${value}\"|" "$ENV_FILE"
  else
    echo "${key}=\"${value}\"" >>"$ENV_FILE"
  fi
}

# remove_env_var KEY — delete KEY's line from .env (used by --reconfigure to
# force the next run to re-ask). No-op if .env or the key is absent.
remove_env_var() {
  local key="$1"
  [[ -f "$ENV_FILE" ]] || return 0
  sed -i "/^${key}=/d" "$ENV_FILE"
}

# Render alertmanager/alertmanager.yml from the template when email is
# configured, or a minimal no-email config otherwise. Alertmanager validates
# every receiver, so the template (which references SMTP settings) can only
# be used when those settings exist.
render_alertmanager() {
  load_env
  local out="$REPO_DIR/alertmanager/alertmanager.yml"
  if [[ -n "${SMTP_USER:-}" ]]; then
    export SMTP_HOST="${SMTP_HOST:-smtp.gmail.com}"
    export SMTP_PORT="${SMTP_PORT:-587}"
    export SMTP_PASS="${SMTP_PASS:-}"
    export ALERT_EMAIL_TO="${ALERT_EMAIL_TO:-$SMTP_USER}"
    export SMTP_USER
    envsubst <"$REPO_DIR/alertmanager/alertmanager.yml.tmpl" >"$out"
    ok "Alertmanager config rendered with email alerts to ${ALERT_EMAIL_TO}"
  else
    cat >"$out" <<'EOF'
# Rendered by pi-sd-monitor: email not configured, alerts go nowhere.
# To enable email, set the SMTP_* variables in .env and re-run
# ./setup.sh (or ./switch.sh local). See README "Email alerts".
route:
  receiver: "null"
receivers:
  - name: "null"
EOF
    ok "Alertmanager config rendered (email disabled — set SMTP_* in .env to enable)"
  fi
}

# Render /etc/alloy/config.alloy from the template using Grafana Cloud
# credentials in .env. Assumes prompt_cloud_credentials ran first.
render_alloy() {
  load_env
  [[ -n "${GRAFANA_CLOUD_URL:-}" ]] || die "GRAFANA_CLOUD_URL missing from .env"
  export GRAFANA_CLOUD_URL GRAFANA_CLOUD_USER GRAFANA_CLOUD_API_KEY
  envsubst <"$REPO_DIR/alloy/config.alloy.tmpl" | $SUDO tee /etc/alloy/config.alloy >/dev/null
  # Alloy runs as the unprivileged 'alloy' user, so the config (which holds the
  # API key) must be group-readable by it — root:root 0640 = permission denied
  # on start. Fall back to 640 if the alloy group isn't present for some reason.
  $SUDO chown root:alloy /etc/alloy/config.alloy 2>/dev/null || true
  $SUDO chmod 640 /etc/alloy/config.alloy
  ok "Alloy config rendered to /etc/alloy/config.alloy"
}

# Ask for Grafana Cloud credentials if they are not already in .env.
prompt_cloud_credentials() {
  load_env
  if [[ -n "${GRAFANA_CLOUD_URL:-}" && -n "${GRAFANA_CLOUD_USER:-}" && -n "${GRAFANA_CLOUD_API_KEY:-}" ]]; then
    ok "Using saved Grafana Cloud credentials from .env"
    return
  fi
  echo
  info "Grafana Cloud credentials (find them at grafana.com -> My Account ->"
  info "your stack (Details) -> Prometheus -> 'Send Metrics' / remote_write details)"
  read -rp "  Remote write URL (https://prometheus-...grafana.net/api/prom/push): " GRAFANA_CLOUD_URL
  read -rp "  Username / Instance ID (a number): " GRAFANA_CLOUD_USER
  read -rsp "  API key / token (input hidden): " GRAFANA_CLOUD_API_KEY
  echo
  [[ -n "$GRAFANA_CLOUD_URL" && -n "$GRAFANA_CLOUD_USER" && -n "$GRAFANA_CLOUD_API_KEY" ]] \
    || die "All three values are required for cloud mode."
  save_env_var GRAFANA_CLOUD_URL "$GRAFANA_CLOUD_URL"
  save_env_var GRAFANA_CLOUD_USER "$GRAFANA_CLOUD_USER"
  save_env_var GRAFANA_CLOUD_API_KEY "$GRAFANA_CLOUD_API_KEY"
  ok "Credentials saved to .env (gitignored, chmod 600)"
}

start_local_stack() {
  render_alertmanager
  info "Starting local stack (Prometheus + Grafana + Alertmanager)..."
  (cd "$REPO_DIR" && $SUDO docker compose up -d)
  local ip
  ip="$(hostname -I 2>/dev/null | awk '{print $1}')"
  ok "Local stack running."
  echo
  echo "  Grafana:      http://${ip:-<pi-ip>}:3000  (login: admin / ${GRAFANA_ADMIN_PASSWORD:-admin})"
  echo "  Prometheus:   http://${ip:-<pi-ip>}:9090"
  echo "  Alertmanager: http://${ip:-<pi-ip>}:9093"
  echo
  echo "  The 'SD Card Health' dashboard is pre-loaded in Grafana."
  echo
  echo "  Give it about a minute for the first data: Prometheus scrapes every 30s"
  echo "  and the dashboard refreshes every 1m. An empty dashboard right now is normal."
}

stop_local_stack() {
  if command -v docker >/dev/null 2>&1 && [[ -f "$REPO_DIR/docker-compose.yml" ]]; then
    info "Stopping local stack..."
    (cd "$REPO_DIR" && $SUDO docker compose down) || true
  fi
}

start_alloy() {
  render_alloy
  info "Starting Grafana Alloy..."
  $SUDO systemctl enable --now alloy
  ok "Alloy is pushing metrics to Grafana Cloud."
  echo
  echo "  Allow about 1–2 minutes before data shows up in Grafana Cloud: Alloy"
  echo "  scrapes every 60s, then there's a little ingestion lag. An empty"
  echo "  dashboard in the first minute is normal, not an error."
}

# True when a URL looks like the Grafana Cloud metrics push endpoint rather than
# the hosted Grafana address — the most common auto-import mix-up.
looks_like_metrics_url() {
  case "$1" in
    *"/api/prom"*|*prometheus-prod-*|*"grafana.net/api/"*) return 0 ;;
    *) return 1 ;;
  esac
}

# Print exactly where the auto-import settings live and how to change them, so a
# failed import always tells the user which file / variables to edit.
import_env_help() {
  echo "  These two settings live in:  $ENV_FILE"
  echo "    GRAFANA_CLOUD_INSTANCE_URL  = your Grafana address, e.g. https://<your-stack>.grafana.net"
  echo "                                  (NOT the prometheus-...grafana.net metrics URL)"
  echo "    GRAFANA_SA_TOKEN            = a Grafana service account token (role Editor), starts 'glsa_'"
  echo "  Fix them the easy way:  ./import-dashboard.sh --reconfigure   (re-asks and re-saves)"
  echo "  Or edit $ENV_FILE by hand, then run:  ./import-dashboard.sh"
}

# Ask for the two values needed to auto-import the dashboard into the hosted
# Grafana (a DIFFERENT credential from the metrics-push token): the Grafana
# instance URL and a service account token. Both optional — a blank answer
# skips auto-import and the caller falls back to manual instructions.
# Returns 0 if both values are available, non-zero to skip.
prompt_cloud_import_credentials() {
  load_env
  if [[ -n "${GRAFANA_CLOUD_INSTANCE_URL:-}" && -n "${GRAFANA_SA_TOKEN:-}" ]]; then
    return 0
  fi
  echo
  info "Auto-import the 'SD Card Health' dashboard into Grafana Cloud now?"
  info "This needs a Grafana service account token (not the metrics token above):"
  info "  Grafana -> Administration -> Users and access -> Service accounts ->"
  info "  Add service account (role: Editor) -> Add service account token."
  # Re-ask on the classic mistake of pasting the metrics push URL here.
  while true; do
    read -rp "  Grafana instance URL (https://<your-stack>.grafana.net), blank to skip: " GRAFANA_CLOUD_INSTANCE_URL
    [[ -n "$GRAFANA_CLOUD_INSTANCE_URL" ]] || { warn "Skipping auto-import."; return 1; }
    if looks_like_metrics_url "$GRAFANA_CLOUD_INSTANCE_URL"; then
      warn "That looks like your metrics push URL, not your Grafana address."
      warn "Use the URL you see when you open Grafana in a browser, e.g. https://<your-stack>.grafana.net"
    else
      break
    fi
  done
  read -rsp "  Service account token (glsa_..., input hidden): " GRAFANA_SA_TOKEN
  echo
  [[ -n "$GRAFANA_SA_TOKEN" ]] || { warn "Skipping auto-import (no token)."; return 1; }
  save_env_var GRAFANA_CLOUD_INSTANCE_URL "$GRAFANA_CLOUD_INSTANCE_URL"
  save_env_var GRAFANA_SA_TOKEN "$GRAFANA_SA_TOKEN"
  ok "Import credentials saved to $ENV_FILE (gitignored, chmod 600)"
}

# POST grafana/dashboards/sd-health.json to the hosted Grafana over its HTTP
# API so the user never has to upload it by hand. Uses GRAFANA_CLOUD_INSTANCE_URL
# + GRAFANA_SA_TOKEN from .env. Returns non-zero (with manual instructions) if
# they're missing or the import fails.
import_cloud_dashboard() {
  load_env
  local dash="$REPO_DIR/grafana/dashboards/sd-health.json"
  [[ -f "$dash" ]] || die "Dashboard JSON not found at $dash"
  if [[ -z "${GRAFANA_CLOUD_INSTANCE_URL:-}" || -z "${GRAFANA_SA_TOKEN:-}" ]]; then
    warn "No Grafana instance URL / service account token set — skipping auto-import."
    echo "  Import by hand: Dashboards -> New -> Import -> upload $dash"
    echo
    import_env_help
    return 1
  fi
  local base="${GRAFANA_CLOUD_INSTANCE_URL%/}"
  # Pre-flight: fail fast with a clear message on the common metrics-URL mix-up,
  # instead of letting curl return a cryptic 404 from the Prometheus endpoint.
  if looks_like_metrics_url "$base"; then
    fail "GRAFANA_CLOUD_INSTANCE_URL is your metrics push URL, not your Grafana address."
    echo "  Got:      $base"
    echo "  Expected: https://<your-stack>.grafana.net  (what you see when you open Grafana)"
    echo
    import_env_help
    return 1
  fi
  info "Importing 'SD Card Health' dashboard into ${base} ..."
  local body resp
  body="$(printf '{"dashboard":%s,"overwrite":true,"folderUid":""}' "$(cat "$dash")")"
  if resp="$(curl -fsS -X POST \
        -H "Authorization: Bearer ${GRAFANA_SA_TOKEN}" \
        -H "Content-Type: application/json" \
        -d "$body" "${base}/api/dashboards/db" 2>&1)"; then
    ok "Dashboard imported into Grafana Cloud."
    local path
    path="$(printf '%s' "$resp" | grep -o '"url":"[^"]*"' | head -1 | sed 's/"url":"//;s/"$//')"
    [[ -n "$path" ]] && echo "  Open: ${base}${path}"
    return 0
  fi
  fail "Dashboard import failed. curl said:"
  echo "  $resp"
  echo
  case "$resp" in
    *401*|*403*) echo "  -> Looks like an auth problem: the token is wrong or lacks the Editor/Admin role." ;;
    *404*)       echo "  -> Looks like the wrong URL: this path doesn't exist on that host." ;;
  esac
  import_env_help
  return 1
}

stop_alloy() {
  if systemctl list-unit-files alloy.service >/dev/null 2>&1; then
    info "Stopping Grafana Alloy..."
    $SUDO systemctl disable --now alloy 2>/dev/null || true
  fi
}
