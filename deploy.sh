#!/usr/bin/env bash
#
# Fleet deploy via Ansible — run this from the repo root (no `cd ansible`).
#
# It's the multi-Pi counterpart to ./setup.sh: it handles Grafana Cloud
# credentials the same way (loads them from .env, prompting + saving once if
# missing), EXPORTS them so the playbook's env-var inheritance works, then runs
# the playbook from the ansible/ directory so ansible.cfg is picked up.
#
# Usage (from the repo root):
#   ./deploy.sh                              # ansible-playbook site.yml
#   ./deploy.sh --limit s1                   # extra args pass through
#   ./deploy.sh switch.yml -e target_mode=cloud
#
set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
# Reuse the scripts' credential helpers: load_env, prompt_cloud_credentials,
# save_env_var, and ENV_FILE (all operate on the repo-root .env).
# shellcheck source=/dev/null
source "$REPO/scripts/common.sh"

load_env

# Offer to capture shared cloud creds if none are set. A local-only fleet can
# just press Enter to skip.
if [[ -z "${GRAFANA_CLOUD_URL:-}" ]]; then
  echo
  info "No Grafana Cloud credentials found in $ENV_FILE."
  read -rp "  Enter them now (needed for cloud-mode hosts)? [y/N]: " ans
  if [[ "${ans,,}" == "y" ]]; then
    prompt_cloud_credentials
  else
    ok "Skipping — fine for a local-only fleet."
  fi
fi

# Export everything in .env so Ansible's lookup('env', 'GRAFANA_CLOUD_*') sees it.
if [[ -f "$ENV_FILE" ]]; then
  set -a
  # shellcheck source=/dev/null
  source "$ENV_FILE"
  set +a
fi

# Default to site.yml; also handle `./deploy.sh --limit s1` (flag-first) by
# inserting the default playbook before the flags.
if [[ $# -eq 0 || "$1" == -* ]]; then
  set -- site.yml "$@"
fi

# Run from ansible/ so ansible.cfg (inventory, roles_path, vault) is loaded.
cd "$REPO/ansible"
exec ansible-playbook "$@"
