#!/usr/bin/env bash
#
# Switch pi-sd-monitor between local and cloud mode without reinstalling.
#
#   ./switch.sh local   stop Alloy, start the local Docker stack
#   ./switch.sh cloud   stop the local stack, start Alloy (asks for Grafana
#                       Cloud credentials only if not already saved in .env)
#
# The collector cron jobs and alert rules are shared by both modes and are
# never touched here. Credentials for both modes stay in .env, so you can
# switch back and forth freely.

set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(dirname "$0")/scripts/common.sh"

TARGET="${1:-}"
if [[ "$TARGET" != "local" && "$TARGET" != "cloud" ]]; then
  echo "Usage: $0 {local|cloud}" >&2
  exit 1
fi

load_env

if [[ "${MODE:-}" == "$TARGET" ]]; then
  warn "Already in $TARGET mode (according to .env) — restarting it anyway."
fi

if [[ "$TARGET" == "local" ]]; then
  command -v docker >/dev/null 2>&1 || die "Docker is not installed. Run ./setup.sh and choose option A first."
  stop_alloy
  start_local_stack
  save_env_var MODE "local"
  ok "Switched to local mode."
else
  command -v alloy >/dev/null 2>&1 || die "Grafana Alloy is not installed. Run ./setup.sh and choose option B first."
  stop_local_stack
  prompt_cloud_credentials
  start_alloy
  save_env_var MODE "cloud"
  # Re-push the dashboard if import creds are already saved; otherwise just hint.
  if [[ -n "${GRAFANA_CLOUD_INSTANCE_URL:-}" && -n "${GRAFANA_SA_TOKEN:-}" ]]; then
    if import_cloud_dashboard; then
      ok "Switched to cloud mode."
    else
      warn "Switched to cloud mode, but the dashboard import failed (see above)."
      echo "  Metrics are flowing; fix the import with: ./import-dashboard.sh --reconfigure"
    fi
  else
    echo "  Tip: run ./import-dashboard.sh to load the dashboard into Grafana Cloud."
    ok "Switched to cloud mode."
  fi
fi
