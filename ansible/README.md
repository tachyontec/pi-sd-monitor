# tachyontec.pi_sd_monitor

[![CI](https://github.com/tachyontec/pi-sd-monitor/actions/workflows/ci.yml/badge.svg)](https://github.com/tachyontec/pi-sd-monitor/actions/workflows/ci.yml)
[![Ansible Galaxy](https://img.shields.io/badge/galaxy-tachyontec.pi__sd__monitor-660198)](https://galaxy.ansible.com/ui/repo/published/tachyontec/pi_sd_monitor/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://github.com/tachyontec/pi-sd-monitor/blob/main/LICENSE)

**Know your Raspberry Pi's SD card is dying *before* it takes your projects down with it.**

SD cards wear out from constant small writes, corrupt silently, and usually announce
themselves only when the Pi refuses to boot. This collection installs a health collector
+ `node_exporter` on every Pi in your inventory and gives you this dashboard — with
optional email alerts, so you can back up and swap the card in time.

![SD Card Health dashboard](https://raw.githubusercontent.com/tachyontec/pi-sd-monitor/main/grafana/dashboards/demo.png)

> **Prefer to let an AI agent do it?** These docs are indexed on
> [Context7](https://context7.com/tachyontec/pi-sd-monitor), so your assistant can read
> them instead of guessing. Run `npx ctx7 setup --claude` once (omit the flag to pick a
> different editor), then describe the fleet you want and end the prompt with
> `use library /tachyontec/pi-sd-monitor`. It knows the inventory layout, every role
> variable and its default, the port overrides, and the local/cloud split.

## Quick start — one Pi or a whole fleet

```bash
ansible-galaxy collection install tachyontec.pi_sd_monitor
```

**`inventory.yml`** — list your Pis:

```yaml
all:
  hosts:
    pi-01:
      ansible_host: 192.168.1.11
      ansible_user: pi
```

**`playbook.yml`** — one role, no variables required:

```yaml
- name: Monitor SD card health
  hosts: all
  become: true
  roles:
    - tachyontec.pi_sd_monitor.pi_sd_monitor
```

```bash
ansible-playbook -i inventory.yml playbook.yml
```

Done. Open **`http://<pi-ip>:3000`** (login `admin` / `admin`) — the **SD Card Health**
dashboard is already provisioned. Data appears about a minute later.

That is the default **local mode**: Prometheus + Grafana + Alertmanager in Docker on the
Pi itself. Everything below is optional.

## Two modes, chosen per host

Mode is a per-host variable, not a flag — one flat inventory can hold both.

| | `pi_sd_monitor_mode: local` (default) | `pi_sd_monitor_mode: cloud` |
| --- | --- | --- |
| Runs on the Pi | Prometheus + Grafana + Alertmanager (Docker) | Grafana Alloy only (tiny agent) |
| Dashboard lives | on the Pi, `:3000` | in your Grafana Cloud stack |
| Alerting | Alertmanager, optional SMTP email | Grafana Cloud alert rules |
| Needs | ~1 GB free RAM (Pi 4/5) | a free Grafana Cloud account |

Switching later is one line in the inventory plus a re-run — no reinstall.

### Cloud mode

Set the mode and the three Grafana Cloud remote-write values:

```yaml
all:
  hosts:
    pi-02:
      ansible_host: 192.168.1.12
      ansible_user: pi
      pi_sd_monitor_mode: cloud
      # URL must end in /api/prom/push (the remote_write endpoint)
      pi_sd_monitor_grafana_cloud_url: "https://prometheus-prod-XX-XXX.grafana.net/api/prom/push"
      pi_sd_monitor_grafana_cloud_user: "123456"
      pi_sd_monitor_grafana_cloud_api_key: "glc_..."
```

All three are asserted before Alloy is installed, so a missing value fails the run with a
clear message instead of leaving a half-configured agent behind. Sharing one stack across
the fleet? See [shared cloud credentials](#shared-cloud-credentials) — set them once, not
per host.

## What it watches

| Signal | Why it matters |
| --- | --- |
| MMC controller errors | CRC errors/timeouts on the SD interface — often the first hint of a degrading card |
| Filesystem error count | ext4 recording real corruption in its superblock — the card is already losing data |
| Root filesystem read-only | The kernel's emergency brake after fatal storage errors — it's failing *right now* |
| I/O error lines in the kernel log | Block-layer read/write failures — a cheap early proxy for bad blocks |
| Bad blocks (deep scan) | A non-destructive read of the whole card — the ground truth |

Quick checks run every 5 minutes; the deep `badblocks` scan runs weekly. Local mode loads
five alert rules into Prometheus out of the box; in cloud mode the same expressions paste
straight into Grafana Cloud alerting
([`alert.rules.yml`](https://github.com/tachyontec/pi-sd-monitor/blob/main/prometheus/alert.rules.yml)).

## Requirements

- Ansible **2.15+** on the control node, SSH + `become` on the targets
- Debian (bullseye/bookworm), Raspberry Pi OS, or Ubuntu (jammy/noble) targets
- Local mode only: Docker + the Compose plugin on the Pi
- Collection dependencies (installed automatically with the collection):
  `community.docker >= 3.10.0`, `community.general >= 8.0.0`

## Variables you're most likely to set

| Variable | Default | Purpose |
| --- | --- | --- |
| `pi_sd_monitor_mode` | `local` | `local` or `cloud` — set per host |
| `pi_sd_monitor_grafana_admin_password` | `admin` | Change this for local mode |
| `pi_sd_monitor_alert_email_to` | `""` | Set it (plus `pi_sd_monitor_smtp_*`) to turn on email alerts |
| `pi_sd_monitor_grafana_cloud_url` / `_user` / `_api_key` | `""` | Required in cloud mode |
| `pi_sd_monitor_quick_cron` / `_deep_cron` | 5 min / Sun 03:00 | Collector schedules |
| `pi_sd_monitor_*_port` | 9100 / 9090 / 9093 / 3000 / 12345 | Override where a Pi already runs that service |

Ports are preflight-checked: a conflict with a pre-existing service fails the run early
rather than half-way through. Full variable reference, including the `node_exporter`
coexistence rules, is in the
[role README](https://github.com/tachyontec/pi-sd-monitor/blob/main/ansible/roles/pi_sd_monitor/README.md).

---

# Working from the git clone

The [pi-sd-monitor repo](https://github.com/tachyontec/pi-sd-monitor) wraps this collection
in ready-made playbooks (`site.yml`, `switch.yml`, `uninstall.yml`) and a `deploy.sh`
front-end. Everything above still applies — this is just a nicer day-to-day workflow.

```bash
git clone https://github.com/tachyontec/pi-sd-monitor.git
cd pi-sd-monitor

cp ansible/inventory.yml.example ansible/inventory.yml   # add your Pi(s)
ansible-galaxy collection install -r ansible/requirements.yml
ansible/bootstrap-vault-pass.sh                          # once per control machine
./deploy.sh
```

Then, one Pi or all of them:

```bash
./deploy.sh                                   # install / update the fleet
./deploy.sh --limit pi-01                     # just one Pi
./deploy.sh switch.yml -e target_mode=cloud   # flip a host to Grafana Cloud
./deploy.sh uninstall.yml -e confirm=true     # clean removal
```

> **`bootstrap-vault-pass.sh` is required even with no secrets.** The repo's
> `ansible.cfg` sets `vault_password_file = ~/.ansible/vault-pass`, and Ansible refuses
> to start when that file is missing — encrypted content or not. The script generates a
> random per-machine password (mode 600) and is safe to re-run.

> **Running `ansible-playbook` directly? Do it from `ansible/`.** `ansible.cfg` lives
> there and defines the inventory, role path, and vault password file; from anywhere else
> Ansible silently ignores it. To stay in the repo root instead, set
> `ANSIBLE_CONFIG=ansible/ansible.cfg` — relative paths inside resolve against the config's
> own location, so inventory and roles still bind correctly. `./deploy.sh` handles this for
> you.

## Shared cloud credentials

Usually every cloud Pi pushes to the **same** Grafana Cloud stack, so repeating the three
credentials per host is noise. Set them once on your control machine and every cloud host
inherits them.

`./deploy.sh` is the easy path: it loads the creds from `.env` (prompting once and saving
them if missing, like `setup.sh` does), **exports** them, and runs the playbook from
`ansible/`. Nothing to remember.

To manage the env vars yourself — they use the same names the scripts store in `.env`, so
auto-loading that file in every shell is the shortest route:

```bash
echo '[ -f ~/pi-sd-monitor/.env ] && set -a && . ~/pi-sd-monitor/.env && set +a' >> ~/.bashrc
```

Or, for a one-off in the current shell, from the `ansible/` directory:

```bash
set -a; source ../.env; set +a
ansible-playbook site.yml
```

> **Gotcha:** the variables must be **exported**, not just set. A plain `source .env`
> makes them shell-local and Ansible — a child process — never sees them, so you hit the
> "credentials must be set" assertion. Use `set -a` (as above) or `export`.

Resolution order per host, highest first: **inline in `inventory.yml`** →
**`vault_grafana_cloud_*`** → **`GRAFANA_CLOUD_*` env var** → empty (fails the assert). A
single host can always override the shared default inline.

## Secrets (optional)

`site.yml` and `switch.yml` load `vault/secrets.yml` **only if it exists**, so a basic
local install needs no vault at all. When you do want secrets — email alerting, a custom
Grafana password, cloud credentials you'd rather not keep in env vars:

```bash
cp vault/secrets.yml.example vault/secrets.yml
# edit vault/secrets.yml with real values
ansible-vault encrypt vault/secrets.yml
```

`vault/secrets.yml.example` documents every expected key with dummy values, so you never
have to reverse-engineer the vault contents. The decryption password lives outside the
repo at `~/.ansible/vault-pass`.

## Inventory

One flat host list for the whole fleet — no `local_mode` / `cloud_mode` groups and no
per-host files. Add a host under `all.hosts`, set `pi_sd_monitor_mode` if it should be
cloud, and put any per-host overrides (a port some pre-existing service already owns, for
instance) inline on that host entry. See
[`inventory.yml.example`](https://github.com/tachyontec/pi-sd-monitor/blob/main/ansible/inventory.yml.example)
for the full pattern. `inventory.yml` itself is gitignored, since it names your real hosts.

---

## More

- **[Full project README](https://github.com/tachyontec/pi-sd-monitor#readme)** — what
  every metric means, the alert thresholds, email setup, troubleshooting, and the
  single-Pi `./setup.sh` path that needs no Ansible at all
- **[Role reference](https://github.com/tachyontec/pi-sd-monitor/blob/main/ansible/roles/pi_sd_monitor/README.md)** — every variable
- **[FAQ](https://github.com/tachyontec/pi-sd-monitor/blob/main/FAQ.md)** — install methods
  compared, `.env` ↔ role-variable mapping, port overrides, metric interpretation, and
  non-ext4 / non-Pi compatibility
- **[Issues](https://github.com/tachyontec/pi-sd-monitor/issues)** ·
  **[Changelog](https://github.com/tachyontec/pi-sd-monitor/blob/main/ansible/CHANGELOG.md)** ·
  **[Contributing](https://github.com/tachyontec/pi-sd-monitor/blob/main/CONTRIBUTING.md)**

## License

MIT — [tachyontec](https://github.com/tachyontec)
