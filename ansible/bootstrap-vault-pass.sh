#!/usr/bin/env bash
#
# Creates ~/.ansible/vault-pass if it doesn't exist yet. ansible.cfg's
# vault_password_file points there, and every playbook in this directory
# fails outright without it — run this once per control machine before
# using ansible-playbook here.
#
# Safe to re-run: does nothing if the file already exists.

set -euo pipefail

VAULT_PASS_FILE="$HOME/.ansible/vault-pass"

if [[ -f "$VAULT_PASS_FILE" ]]; then
  echo "$VAULT_PASS_FILE already exists — leaving it alone."
  exit 0
fi

mkdir -p "$(dirname "$VAULT_PASS_FILE")"
chmod 700 "$(dirname "$VAULT_PASS_FILE")"
openssl rand -base64 32 > "$VAULT_PASS_FILE"
chmod 600 "$VAULT_PASS_FILE"

echo "Created $VAULT_PASS_FILE"
echo "Next: cp vault/secrets.yml.example vault/secrets.yml, fill in real values, then:"
echo "  ansible-vault encrypt vault/secrets.yml"
