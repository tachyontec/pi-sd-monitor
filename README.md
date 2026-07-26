# pi-sd-monitor

[![CI](https://github.com/tachyontec/pi-sd-monitor/actions/workflows/ci.yml/badge.svg)](https://github.com/tachyontec/pi-sd-monitor/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/tachyontec/pi-sd-monitor?sort=semver)](https://github.com/tachyontec/pi-sd-monitor/releases)
[![Ansible Galaxy](https://img.shields.io/badge/galaxy-tachyontec.pi__sd__monitor-660198)](https://galaxy.ansible.com/ui/repo/published/tachyontec/pi_sd_monitor/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

**Know your Raspberry Pi's SD card is dying *before* it takes your projects down with it.**

SD card failure is the #1 cause of mysterious Raspberry Pi problems. Cards wear out from
constant small writes, corrupt silently, and usually announce themselves only when the Pi
refuses to boot. This project watches for the early warning signs and shows them on a
Grafana dashboard — with optional email alerts so you can back up and swap the card in time.

![Demo Dashboard](./grafana/dashboards/demo.png)

> **Prefer to let an AI agent do it?** These docs are indexed on
> [Context7](https://context7.com/tachyontec/pi-sd-monitor), so your assistant can read
> them instead of guessing. Run `npx ctx7 setup --claude` once (omit the flag to pick a
> different editor), then ask for what you want and end the prompt with
> `use library /tachyontec/pi-sd-monitor` — that skips the lookup step and points it
> straight at this project. It knows the inventory format, every `.env` and Ansible
> variable, the port overrides, and what each metric means.

## Quick start

The recommended way — works for **one Pi or a whole fleet**, run entirely from your
own machine (nothing cloned on the Pi). List your Pis in one `inventory.yml`, then
**one command from the repo root**:

```bash
git clone https://github.com/tachyontec/pi-sd-monitor.git
cd pi-sd-monitor

# 1. List your Pi(s): copy the example, add each host's IP + SSH user.
cp ansible/inventory.yml.example ansible/inventory.yml
${EDITOR:-nano} ansible/inventory.yml

# 2. Install the Ansible collections + create the vault password file (one time each),
#    then deploy the whole fleet.
ansible-galaxy collection install -r ansible/requirements.yml
ansible/bootstrap-vault-pass.sh
./deploy.sh
```

Where the **SD Card Health** dashboard ends up depends on each host's mode:

1. `pi_sd_monitor_mode: local` → Grafana on the Pi itself, `http://<pi-ip>:3000` (or the port you set)
2. `pi_sd_monitor_mode: cloud` → your Grafana Cloud stack (push it there with `./import-dashboard.sh`)

Needs only Ansible + SSH access to the Pis; no secrets or vault content for a plain local
install (Ansible still wants a vault password file — `ansible/bootstrap-vault-pass.sh`
creates one, once per control machine).

`./deploy.sh` wraps `ansible-playbook`, and for cloud fleets loads or prompts your Grafana Cloud 
credentials automatically. 

Same command handles day-to-day, one Pi or all of them:

```bash
./deploy.sh                                   # install / update the whole fleet
./deploy.sh --limit pi-01                     # just one Pi
./deploy.sh switch.yml -e target_mode=cloud   # flip to Grafana Cloud
./deploy.sh switch.yml -e target_mode=local   # flip back to local Docker
./deploy.sh uninstall.yml -e confirm=true     # clean removal
```

**Local vs cloud is a per-host setting**, not a flag: give a host
`pi_sd_monitor_mode: cloud` in `inventory.yml` and it installs Grafana Alloy
instead of the Docker stack. Omit it and the host defaults to local — change that
one line to switch a Pi. Cloud hosts also need Grafana Cloud credentials; set them
**once** as `GRAFANA_CLOUD_*` env vars on your laptop (or in `.env`) and the whole
fleet inherits them (per-host inline values override). Prefer raw `ansible-playbook`
over `deploy.sh`? Run it from the `ansible/` folder (where `ansible.cfg` lives). Both
are covered in [`ansible/README.md`](ansible/README.md).

> **Just one Pi, the fastest taste?** SSH into it, `git clone` this repo there, and
> run `./setup.sh` — one interactive question, no Ansible needed. The trade-off is
> the repo then lives on the Pi and you repeat it per Pi; the inventory path above
> scales without that. See [Install](#install) for the script-based flow.

> **Already have an Ansible setup?** Skip the clone and pull just the role from Galaxy:
> `ansible-galaxy collection install tachyontec.pi_sd_monitor`, then add
> `tachyontec.pi_sd_monitor.pi_sd_monitor` to a play. See
> [`ansible/README.md`](ansible/README.md).

## What it watches

| Signal | Why it matters |
|---|---|
| MMC controller errors | The SD interface reporting CRC errors/timeouts — often the first hint of a degrading card (or bad power) |
| Filesystem error count | ext4 recording actual corruption in its superblock — the card is already losing data |
| Root filesystem read-only | The kernel's emergency brake after fatal storage errors — the card is failing *right now* |
| I/O error lines in the kernel log | Block-layer read/write failures — a cheap early proxy for bad blocks |
| Bad blocks (deep scan) | A real, non-destructive read scan of the whole card — the ground truth |

## How it works

```
 ┌──────────────────────────────── Raspberry Pi ────────────────────────────────┐
 │                                                                              │
 │  cron ──> sd-health-collector.sh ──> textfile ──> node_exporter (:9100)      │
 │           (quick: every 5 min)        metrics          │                     │
 │           (deep:  weekly scan)                         │                     │
 │                                          ┌─────────────┴────────────┐        │
 │                              Option A    │                          │  Option B
 │                              Prometheus + Grafana         Grafana Alloy ─────┼──> Grafana Cloud
 │                              + Alertmanager (Docker)      (tiny agent)       │    (free tier)
 └──────────────────────────────────────────────────────────────────────────────┘
```

Both options share the same collector, metrics, and alert rules. You can switch between
them at any time with `./switch.sh` — no reinstall.

## Prerequisites

- A Raspberry Pi (any model) running Raspberry Pi OS or another Debian-based distro
- Root filesystem on ext4 (the Raspberry Pi OS default)
- Internet access for the install. *Can work without internet later, but need an alternative alerting mechanism*
- **Option A** additionally wants ~1 GB of free RAM for Prometheus + Grafana
  (fine on a Pi 4/5; tight on a Pi Zero — use option B there)
- **Option B** needs a free [Grafana Cloud](https://grafana.com/products/cloud/) account, or another server with grafana installed.

## Install

```bash
git clone https://github.com/tachyontec/pi-sd-monitor.git
cd pi-sd-monitor
./setup.sh
```

The installer sets up the shared parts (node_exporter, the collector, cron schedules),
then asks **one question**:

### Option A — everything on the Pi

Installs Docker (if missing) and starts Prometheus, Grafana, and Alertmanager locally.
When it finishes, open:

```
http://<your-pi-ip>:3000        login: admin / admin
```

The **SD Card Health** dashboard is already there. Change the admin password on first
login (or set `GRAFANA_ADMIN_PASSWORD` in `.env` before running setup).

### Option B — Grafana Cloud (free tier)

Skips Docker entirely and installs [Grafana Alloy](https://grafana.com/docs/alloy/latest/),
a lightweight agent that pushes metrics to Grafana Cloud. You'll be asked for three values,
found in your Grafana Cloud account under **your stack → Prometheus → Send Metrics**:

1. Remote write URL (looks like `https://prometheus-prod-XX-XXX.grafana.net/api/prom/push`)
2. Username / Instance ID (a number)
3. API token

They're saved to `.env` (gitignored, `chmod 600`) so you're never asked twice.

**Getting the dashboard in** — setup then offers to push it into Grafana Cloud for
you, so there's no manual upload. That needs one extra credential: a Grafana
**service account token** (Grafana → *Administration → Users and access → Service
accounts → Add service account*, role **Editor**, then *Add token*). This is
separate from the metrics token above. Paste it plus your stack URL
(`https://<your-stack>.grafana.net`) when asked, and the **SD Card Health**
dashboard lands in your stack automatically. You can re-run it any time with
`./import-dashboard.sh`.

Prefer to do it by hand? Skip the prompt and use **Dashboards → New → Import**,
uploading `grafana/dashboards/sd-health.json` from this repo — it no longer errors
on the datasource; Grafana binds it to your stack's Prometheus on import.

## Day-to-day

```bash
./status.sh            # SD health right in your terminal — no browser needed
./switch.sh local      # move to the local Docker stack
./switch.sh cloud      # move to Grafana Cloud
./import-dashboard.sh  # push the dashboard into Grafana Cloud (cloud mode)
./uninstall.sh         # clean removal
```

`switch.sh` remembers credentials for both modes in `.env`, so switching back and forth
is instant and never re-asks for anything it already knows.

### Changing the schedules

Defaults: quick check every 5 minutes, deep scan weekly (Sunday 03:00). Edit
`QUICK_CRON` / `DEEP_CRON` in `.env` (standard cron syntax) and re-run `./setup.sh` —
it's idempotent and only rewrites what changed. The deep scan reads the entire card
(measured: ~15 minutes for a 32 GB card on a Pi 4), so keep it infrequent: weekly is a
good default, monthly is fine for a Pi that mostly idles.

## Email alerts (optional)

Local mode ships with Alertmanager. To get emails when something fires:

1. **Gmail users**: turn on 2-Step Verification, then create an
   [App Password](https://myaccount.google.com/apppasswords) — Gmail will not accept
   your normal password from Alertmanager.
2. Add to `.env`:

   ```bash
   SMTP_HOST="smtp.gmail.com"
   SMTP_PORT="587"
   SMTP_USER="you@gmail.com"
   SMTP_PASS="your-16-char-app-password"
   ALERT_EMAIL_TO="you@gmail.com"
   ```

3. Apply: `./switch.sh local` (or re-run `./setup.sh`).

Any SMTP provider works — Gmail is just the settings shown above.

**Cloud mode note:** Alertmanager only runs in local mode. In cloud mode, recreate the
alerts in Grafana Cloud (**Alerting → Alert rules**) using the expressions from
[`prometheus/alert.rules.yml`](prometheus/alert.rules.yml) — they paste straight in, and
Grafana Cloud's free tier can email you directly.

## The alerts

| Alert | Fires when | Severity |
|---|---|---|
| `SDCardFilesystemErrors` | ext4 records any filesystem error | critical |
| `SDCardRootfsReadOnly` | `/` is mounted read-only | critical |
| `SDCardMMCErrorsHigh` | more than 5 mmc errors in the kernel log for 5+ min | warning |
| `SDCardBadBlocksDetected` | the deep scan finds any unreadable block | critical |
| `SDHealthCollectorStale` | no metrics collected for 15+ min (the monitor itself broke) | warning |

Thresholds live in [`prometheus/alert.rules.yml`](prometheus/alert.rules.yml) — edit and
restart Prometheus (`sudo docker compose restart prometheus`) to tune them.

## What the metrics mean

**`sdhealth_dmesg_mmc_errors`** — mmc controller error/timeout lines in the kernel log.
The mmc subsystem drives the SD card slot; errors here mean the Pi and the card are
having trouble talking. Occasional errors can be a marginal power supply or a badly
seated card. A steadily climbing count is a card wearing out. Resets on reboot (it reads
the kernel ring buffer), so watch the trend, not the absolute number.

**`sdhealth_filesystem_errors`** — the error count ext4 keeps in its superblock, read via
`tune2fs`. Unlike dmesg, this survives reboots. Any non-zero value means the filesystem
has hit real corruption: back up immediately, then run `fsck` (easiest: from another
machine with the card in a USB reader). This is the single most important metric here.

**`sdhealth_rootfs_read_only`** — `1` when `/` is mounted read-only. When ext4 hits
errors it can't handle, the kernel remounts the filesystem read-only to prevent further
damage. Your Pi may look "up" (pings, maybe serves pages) while nothing can write — logs,
databases and updates all silently failing. This is the "it's happening right now" alarm.

**`sdhealth_bad_blocks_dmesg`** — block-layer I/O error and bad-block mentions in the
kernel log. Cheap to collect every few minutes, so it's the early-warning proxy between
deep scans. Also resets on reboot.

**`sdhealth_bad_blocks_scan`** — the ground truth: a full read of every block on the card
(`badblocks`, read-only, safe on a mounted system), counting blocks that couldn't be read.
Healthy cards — even old ones — report **zero**. SD cards remap failing blocks internally
until they run out of spares; by the time unreadable blocks surface, the card is at the
end of its life. Any non-zero value: replace the card.

**`sdhealth_boot_time_seconds`** — the Unix timestamp the system booted, derived from
`/proc/uptime`. The dmesg-based counters above reset on reboot, so this is what tells you
whether a counter dropped because the card got better (it didn't) or because the Pi
restarted. The dashboard shows it as "Time Since Reboot".

**`sdhealth_bad_blocks_scan_timestamp_seconds`** / **`sdhealth_collector_last_run_timestamp_seconds`**
— when the deep scan / collector last ran. These exist so the dashboard and the
`SDHealthCollectorStale` alert can tell you when the monitoring itself has silently
stopped — a frozen metric looks exactly like a healthy one otherwise.

## Project layout

```
setup.sh                          single-Pi installer (run this first)
deploy.sh                         fleet installer via Ansible (runs from repo root)
switch.sh                         move between local and cloud mode
status.sh                         terminal health readout
import-dashboard.sh               push the dashboard into Grafana Cloud (cloud mode)
uninstall.sh                      clean removal
scripts/sd-health-collector.sh    the collector (quick + deep modes)
scripts/common.sh                 shared helpers for the scripts above
prometheus/prometheus.yml         Prometheus scrape config (local mode)
prometheus/alert.rules.yml        alert rules (both modes)
alertmanager/alertmanager.yml.tmpl  email alerting template
alloy/config.alloy.tmpl           Grafana Cloud push agent template (cloud mode)
grafana/                          datasource + dashboard auto-provisioning
docker-compose.yml                local stack: Prometheus + Grafana + Alertmanager
.env.example                      all settings, documented
ansible/                          the recommended install path — one Pi or a fleet (see "Quick start" and ansible/README.md)
```

## Troubleshooting

- **`./status.sh` says no metrics found** — the collector hasn't run yet. Run it once by
  hand: `sudo ./scripts/sd-health-collector.sh quick`, then check again.
- **Dashboard is empty** — is node_exporter up? `curl -s localhost:9100/metrics | grep sdhealth`
  should show your metrics. If it shows nothing, re-run `./setup.sh`.
- **No alert emails** — Gmail requires an App Password (see above). Check Alertmanager's
  view of the world at `http://<pi-ip>:9093`.
- **Deep scan never ran** — it waits for its cron slot (default Sunday 03:00). Run one now
  with `sudo ./scripts/sd-health-collector.sh deep` (expect ~15 minutes on a 32 GB card).

More questions — install methods, per-host overrides, ports, metric interpretation,
non-ext4 setups — are answered in [FAQ.md](FAQ.md).

## Contributing

Issues and PRs welcome — see [CONTRIBUTING.md](CONTRIBUTING.md) for the workflow
(branching, rebasing, CI, releases).

## License

[MIT](LICENSE)
