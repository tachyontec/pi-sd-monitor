#!/usr/bin/env bash
#
# Remove everything pi-sd-monitor set up on this Pi.
#
# Left installed on purpose (they're general-purpose and other things may use
# them): Docker, node_exporter, Grafana Alloy, e2fsprogs. The script prints
# how to remove those too if you want a full cleanup.

set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(dirname "$0")/scripts/common.sh"

echo
read -rp "Remove pi-sd-monitor (cron jobs, metrics, containers)? [y/N]: " confirm
[[ "${confirm,,}" == "y" ]] || { echo "Aborted."; exit 0; }

info "Removing collector cron jobs..."
$SUDO rm -f "$CRON_FILE"
ok "Removed $CRON_FILE"

info "Removing collected metrics..."
$SUDO rm -f "$TEXTFILE_DIR/sd_health_quick.prom" "$TEXTFILE_DIR/sd_health_deep.prom"
ok "Removed metric files from $TEXTFILE_DIR"

stop_alloy
$SUDO rm -f /etc/alloy/config.alloy 2>/dev/null || true

if command -v docker >/dev/null 2>&1; then
  info "Stopping and removing containers + stored dashboard data..."
  # Preferred: a clean `compose down` (also removes the named volumes).
  if [[ -f "$REPO_DIR/docker-compose.yml" ]]; then
    (cd "$REPO_DIR" && $SUDO docker compose down -v) || true
  fi
  # Fallback: force-remove the stack containers by their fixed names, in case
  # compose couldn't (run from a different clone, or the compose file is gone).
  for c in sdmon-prometheus sdmon-grafana sdmon-alertmanager; do
    if $SUDO docker ps -a --format '{{.Names}}' | grep -qx "$c"; then
      $SUDO docker rm -f "$c" >/dev/null 2>&1 || true
    fi
  done
  ok "Local stack removed"
fi

echo
ok "pi-sd-monitor removed."
echo
echo "  Still installed (remove manually if you don't need them):"
echo "    sudo apt-get remove prometheus-node-exporter   # host metrics exporter"
echo "    sudo apt-get remove alloy                      # Grafana Cloud agent"
echo "    Docker: https://docs.docker.com/engine/install/debian/#uninstall-docker-engine"
echo
echo "  Your credentials are still in .env — delete it if you're done:  rm .env"
