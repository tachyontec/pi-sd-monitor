#!/usr/bin/env bash
#
# Import the 'SD Card Health' dashboard into your Grafana Cloud stack over the
# Grafana HTTP API — no manual "Dashboards → Import → upload" step needed.
#
#   ./import-dashboard.sh                push using the saved settings in .env
#   ./import-dashboard.sh --reconfigure  forget the saved settings and re-ask
#                                        (use this if the URL or token was wrong)
#
# It needs two values, asked once then remembered in .env:
#   GRAFANA_CLOUD_INSTANCE_URL   your Grafana address, e.g. https://<your-stack>.grafana.net
#                                (NOT the prometheus-...grafana.net metrics URL)
#   GRAFANA_SA_TOKEN             a Grafana service account token (glsa_...)
#
# Create the token in Grafana: Administration → Users and access →
# Service accounts → Add service account (role: Editor) → Add token.
# This is a DIFFERENT credential from the metrics-push token used by Alloy.

set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(dirname "$0")/scripts/common.sh"

load_env

if [[ "${1:-}" == "--reconfigure" || "${1:-}" == "--reset" ]]; then
  info "Forgetting saved import settings — you'll be asked again."
  remove_env_var GRAFANA_CLOUD_INSTANCE_URL
  remove_env_var GRAFANA_SA_TOKEN
  unset GRAFANA_CLOUD_INSTANCE_URL GRAFANA_SA_TOKEN
fi

prompt_cloud_import_credentials || die "Need a Grafana instance URL and service account token to import."
import_cloud_dashboard
