# Security Policy

## Reporting a vulnerability

If you find a security issue — e.g. a credential handling bug, a way the
install scripts could leak `.env`/vault secrets, or an injection issue in the
collector — please report it privately rather than opening a public issue.

Use [GitHub's private vulnerability reporting](https://github.com/tachyontec/pi-sd-monitor/security/advisories/new)
for this repo. You should get an initial response within a few days.

## Scope notes

This project stores credentials (Grafana Cloud tokens, SMTP passwords) in a
local `.env` file (gitignored, `chmod 600`) and optionally an Ansible Vault.
Neither is ever transmitted anywhere except to the services they're
credentials for (Grafana Cloud, your SMTP provider). If you find a path where
these could be exposed (logged, written world-readable, echoed in CI, etc.),
that's a valid report.
