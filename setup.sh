#!/usr/bin/env bash
#
# pi-sd-monitor installer.
#
# Installs node_exporter + the SD health collector (both modes), then asks one
# question: monitor locally with Docker (option A) or push to Grafana Cloud
# (option B). Safe to re-run at any time — it only changes what needs changing.

set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(dirname "$0")/scripts/common.sh"

echo
echo "  pi-sd-monitor — SD card health monitoring for Raspberry Pi"
echo "  ==========================================================="
echo

command -v apt-get >/dev/null 2>&1 || die "This installer needs a Debian-based OS (Raspberry Pi OS, Ubuntu)."

load_env

# ---------------------------------------------------------------------------
# 1. Shared base: packages, node_exporter textfile collector, cron jobs
# ---------------------------------------------------------------------------
info "Installing base packages (node_exporter, e2fsprogs, envsubst)..."
$SUDO apt-get update -qq
$SUDO apt-get install -y -qq prometheus-node-exporter e2fsprogs gettext-base curl >/dev/null
ok "Base packages installed"

info "Configuring node_exporter textfile collector..."
# The Debian/Ubuntu/Raspberry Pi OS package already reads textfile metrics
# from $TEXTFILE_DIR out of the box — no flags or drop-ins needed.
$SUDO mkdir -p "$TEXTFILE_DIR"
$SUDO systemctl enable --now prometheus-node-exporter
ok "node_exporter running on :9100 with textfile collector at $TEXTFILE_DIR"

# Collector schedules. Defaults: quick every 5 minutes, deep scan weekly on
# Sunday at 03:00. To change, edit QUICK_CRON / DEEP_CRON in .env and re-run
# this script — it rewrites the cron file idempotently.
QUICK_CRON="${QUICK_CRON:-*/5 * * * *}"
DEEP_CRON="${DEEP_CRON:-0 3 * * 0}"
save_env_var QUICK_CRON "$QUICK_CRON"
save_env_var DEEP_CRON "$DEEP_CRON"

info "Installing collector cron jobs (quick: '$QUICK_CRON', deep: '$DEEP_CRON')..."
chmod +x "$REPO_DIR/scripts/sd-health-collector.sh"
$SUDO tee "$CRON_FILE" >/dev/null <<EOF
# Installed by pi-sd-monitor setup.sh — safe to delete to stop collection.
# Runs as root: dmesg and badblocks need it.
SHELL=/bin/bash
$QUICK_CRON root $REPO_DIR/scripts/sd-health-collector.sh quick
$DEEP_CRON root $REPO_DIR/scripts/sd-health-collector.sh deep
EOF
ok "Cron jobs installed at $CRON_FILE"

info "Running the first quick collection now..."
$SUDO "$REPO_DIR/scripts/sd-health-collector.sh" quick
ok "First metrics written — check ./status.sh any time"

# ---------------------------------------------------------------------------
# 2. The one question: local or cloud?
# ---------------------------------------------------------------------------
echo
echo "  Where do you want to see your dashboards?"
echo
echo "    A) Locally on this Pi  — Docker runs Prometheus + Grafana here."
echo "       Best if the Pi has ~1 GB RAM to spare and you're on the same network."
echo
echo "    B) Grafana Cloud       — free tier, nothing heavy runs on the Pi."
echo "       Best for older/smaller Pis. Needs a free grafana.com account."
echo
MODE_CHOICE=""
while [[ "$MODE_CHOICE" != "A" && "$MODE_CHOICE" != "B" ]]; do
  read -rp "  Choose A or B [A]: " MODE_CHOICE
  MODE_CHOICE="${MODE_CHOICE:-A}"
  MODE_CHOICE="${MODE_CHOICE^^}"
done
echo

if [[ "$MODE_CHOICE" == "A" ]]; then
  # -------------------------------------------------------------------------
  # Option A: local Docker stack
  # -------------------------------------------------------------------------
  if ! command -v docker >/dev/null 2>&1; then
    info "Installing Docker (this can take a few minutes on a Pi)..."
    curl -fsSL https://get.docker.com | $SUDO sh
    ok "Docker installed"
  else
    ok "Docker already installed"
  fi
  save_env_var MODE "local"
  start_local_stack
else
  # -------------------------------------------------------------------------
  # Option B: Grafana Cloud via Alloy
  # -------------------------------------------------------------------------
  if ! command -v alloy >/dev/null 2>&1; then
    info "Installing Grafana Alloy..."
    $SUDO mkdir -p /etc/apt/keyrings
    curl -fsSL https://apt.grafana.com/gpg.key | gpg --dearmor | $SUDO tee /etc/apt/keyrings/grafana.gpg >/dev/null
    echo "deb [signed-by=/etc/apt/keyrings/grafana.gpg] https://apt.grafana.com stable main" | \
      $SUDO tee /etc/apt/sources.list.d/grafana.list >/dev/null
    $SUDO apt-get update -qq
    $SUDO apt-get install -y -qq alloy >/dev/null
    ok "Alloy installed"
  else
    ok "Alloy already installed"
  fi
  prompt_cloud_credentials
  save_env_var MODE "cloud"
  start_alloy
  # Offer to push the dashboard straight into Grafana Cloud so there's no
  # manual "Import → upload" step. Skipping is fine — falls back to instructions.
  # A failed import is non-fatal (metrics still flow), but we remember it so the
  # closing message reflects reality instead of a blanket "Setup complete".
  if prompt_cloud_import_credentials; then
    import_cloud_dashboard || IMPORT_FAILED=1
  else
    echo
    echo "  When you're ready, import the dashboard with:  ./import-dashboard.sh"
    echo "  (or by hand: Dashboards -> New -> Import -> upload grafana/dashboards/sd-health.json)"
  fi
fi

echo
if [[ "${IMPORT_FAILED:-0}" -eq 1 ]]; then
  warn "Setup finished, but the dashboard auto-import did not complete (see the error above)."
  echo "  Metrics are still being collected and pushed to Grafana Cloud — only the"
  echo "  dashboard step needs attention. Fix and retry with:"
  echo
  echo "    ./import-dashboard.sh --reconfigure"
  echo
  echo "  Other useful commands:"
else
  ok "Setup complete. Useful commands:"
fi
echo
echo "    ./status.sh          show current SD card health in the terminal"
echo "    ./switch.sh local    switch to the local Docker stack"
echo "    ./switch.sh cloud    switch to Grafana Cloud"
echo "    ./uninstall.sh       remove everything this installer set up"
echo
echo "  To enable email alerts (local mode), see the README section 'Email alerts'."
