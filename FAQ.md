# pi-sd-monitor FAQ

Common questions about installing, configuring, and operating pi-sd-monitor.
For the overview and walkthrough, see [README.md](README.md).

## Install & setup

### Which install method should I use?

Three paths, same result on the Pi:

| Method | Command | Use when |
|---|---|---|
| Ansible (recommended) | `./deploy.sh` | One Pi or a fleet, run from your own machine — nothing cloned on the Pi |
| Script installer | `./setup.sh` (on the Pi) | Fastest single-Pi taste; the repo then lives on the Pi |
| Galaxy collection | `ansible-galaxy collection install tachyontec.pi_sd_monitor` | You already have an Ansible setup and want just the role |

```bash
git clone https://github.com/tachyontec/pi-sd-monitor.git
cd pi-sd-monitor
cp ansible/inventory.yml.example ansible/inventory.yml
ansible-galaxy collection install -r ansible/requirements.yml
ansible/bootstrap-vault-pass.sh
./deploy.sh
```

### How do I add a Raspberry Pi to the fleet?

Add a host block to `ansible/inventory.yml`. It's one flat host list — no groups.
Each host picks its own mode inline; omit `pi_sd_monitor_mode` and it defaults to `local`.

```yaml
all:
  hosts:
    pi-01:
      ansible_host: 192.168.1.11
      ansible_user: pi
      # pi_sd_monitor_mode: local   # default, can be omitted

    pi-02:
      ansible_host: 192.168.1.12
      ansible_user: pi
      pi_sd_monitor_mode: cloud     # Alloy → Grafana Cloud, no Docker on this Pi
```

Then `./deploy.sh` (whole fleet) or `./deploy.sh --limit pi-01` (one host).
`inventory.yml` is gitignored; `inventory.yml.example` is the committed template.

### Why does it ask for a vault password when I have no secrets?

Ansible wants a vault password file even when nothing is encrypted. Run
`ansible/bootstrap-vault-pass.sh` once per control machine and it's handled.

### Do I need to install anything on the Pi first?

No. The Ansible path needs only SSH access; it installs node_exporter, the collector,
and (in local mode) Docker on the target. Your control machine needs Ansible.

## Modes: local vs cloud

### What's the difference between local and cloud mode?

- **local** — Prometheus + Grafana + Alertmanager run on the Pi in Docker.
  Self-contained, dashboard at `http://<pi-ip>:3000`. Wants ~1 GB free RAM.
- **cloud** — Grafana Alloy (a small agent) pushes metrics to Grafana Cloud.
  Nothing heavy on the Pi. Good for a Pi Zero.

Both share the same collector, metrics, and alert rules. Alertmanager only runs in
local mode; in cloud mode you recreate the alerts in Grafana Cloud.

### How do I switch between local and cloud?

```bash
./deploy.sh switch.yml -e target_mode=cloud   # Ansible / fleet
./deploy.sh switch.yml -e target_mode=local

./switch.sh cloud                             # single Pi, on the Pi
./switch.sh local
```

No reinstall. `switch.sh` remembers credentials for both modes in `.env`, so switching
back doesn't re-prompt for anything it already knows.

### Can I set the mode per host instead of globally?

Yes — mode is a per-host setting, not a flag. Give a host `pi_sd_monitor_mode: cloud`
in `inventory.yml` and only that host installs Alloy.

### Do I have to repeat Grafana Cloud credentials for every host?

No. Set `GRAFANA_CLOUD_URL`, `GRAFANA_CLOUD_USER`, and `GRAFANA_CLOUD_API_KEY` once as
env vars on your control machine (or in `.env`) and the whole fleet inherits them.
Per-host inline values override the shared default:

```yaml
    pi-03:
      ansible_host: 192.168.1.13
      ansible_user: pi
      pi_sd_monitor_mode: cloud
      pi_sd_monitor_grafana_cloud_url: "https://prometheus-prod-XX-XXX.grafana.net/api/prom/push"
      pi_sd_monitor_grafana_cloud_user: "123456"
      pi_sd_monitor_grafana_cloud_api_key: "glc_..."
```

The URL must end in `/api/prom/push` — that's the remote_write endpoint.

### Why are there two different Grafana Cloud tokens?

They do different jobs:

- **Metrics token** (`GRAFANA_CLOUD_API_KEY`, `glc_...`) — Alloy uses it to push metrics.
  Found under *your stack → Prometheus → Send Metrics*.
- **Service account token** (`GRAFANA_SA_TOKEN`, `glsa_...`) — used only to import the
  dashboard over Grafana's HTTP API. Create at *Administration → Users and access →
  Service accounts → role Editor → Add token*.

You can skip the second one and import `grafana/dashboards/sd-health.json` by hand via
**Dashboards → New → Import**.

## Configuration

### What settings are available?

Script installs read `.env`; Ansible installs use role variables. Equivalents:

| `.env` | Ansible variable | Default |
|---|---|---|
| `MODE` | `pi_sd_monitor_mode` | `local` |
| `QUICK_CRON` | `pi_sd_monitor_quick_cron` | every 5 min |
| `DEEP_CRON` | `pi_sd_monitor_deep_cron` | Sun 03:00 |
| `GRAFANA_ADMIN_PASSWORD` | `pi_sd_monitor_grafana_admin_password` | `admin` |
| `SMTP_HOST` | `pi_sd_monitor_smtp_host` | `smtp.gmail.com` |
| `SMTP_PORT` | `pi_sd_monitor_smtp_port` | `587` |
| `SMTP_USER` | `pi_sd_monitor_smtp_user` | — |
| `SMTP_PASS` | `pi_sd_monitor_smtp_pass` | — |
| `ALERT_EMAIL_TO` | `pi_sd_monitor_alert_email_to` | — |
| `GRAFANA_CLOUD_URL` | `pi_sd_monitor_grafana_cloud_url` | — |
| `GRAFANA_CLOUD_USER` | `pi_sd_monitor_grafana_cloud_user` | — |
| `GRAFANA_CLOUD_API_KEY` | `pi_sd_monitor_grafana_cloud_api_key` | — |
| `GRAFANA_CLOUD_INSTANCE_URL` | — | — |
| `GRAFANA_SA_TOKEN` | — | — |

Ansible-only: `pi_sd_monitor_install_dir` (`/opt/pi-sd-monitor`),
`pi_sd_monitor_textfile_dir` (`/var/lib/prometheus/node-exporter`),
`pi_sd_monitor_cron_file` (`/etc/cron.d/sd-health-monitor`),
`pi_sd_monitor_check_ports` (`true`).

`.env` is gitignored and `chmod 600` because it can hold credentials.

### What ports does it use, and can I change them?

| Service | Default | Ansible variable |
|---|---|---|
| node_exporter | 9100 | `pi_sd_monitor_node_exporter_port` |
| Prometheus | 9090 | `pi_sd_monitor_prometheus_port` |
| Alertmanager | 9093 | `pi_sd_monitor_alertmanager_port` |
| Grafana | 3000 | `pi_sd_monitor_grafana_port` |
| Alloy | 12345 | `pi_sd_monitor_alloy_http_port` |

Override per host in `inventory.yml` when a Pi already runs something on one of these:

```yaml
    pi-03:
      ansible_host: 192.168.1.13
      ansible_user: pi
      pi_sd_monitor_node_exporter_port: 9110
```

A preflight check fails the play if a configured port is already bound by something
other than this role's own service. Disable with `pi_sd_monitor_check_ports: false`.

The local stack runs with `network_mode: host`, so container ports are the host's.

### How do I change the scan schedules?

Defaults: quick check every 5 minutes, deep scan weekly (Sunday 03:00).

Script install — edit `.env` (standard cron syntax) and re-run `./setup.sh`, which is
idempotent and only rewrites what changed:

```bash
QUICK_CRON="*/5 * * * *"
DEEP_CRON="0 3 1 * *"    # monthly instead of weekly
```

Ansible — the cron fields are a mapping, not a string:

```yaml
pi_sd_monitor_deep_cron:
  minute: "0"
  hour: "3"
  day: "1"
  month: "*"
  weekday: "*"
```

The deep scan reads the entire card (~15 minutes for a 32 GB card on a Pi 4), so keep it
infrequent. Weekly is a good default; monthly is fine for a Pi that mostly idles.

### How do I set up email alerts?

Local mode only — Alertmanager doesn't run in cloud mode. For Gmail, turn on 2-Step
Verification and create an [App Password](https://myaccount.google.com/apppasswords);
Gmail will not accept your normal password.

```bash
SMTP_HOST="smtp.gmail.com"
SMTP_PORT="587"
SMTP_USER="you@gmail.com"
SMTP_PASS="your-16-char-app-password"
ALERT_EMAIL_TO="you@gmail.com"
```

Apply with `./switch.sh local` or re-run `./setup.sh`. Any SMTP provider works.

In cloud mode, recreate the alerts in Grafana Cloud (**Alerting → Alert rules**) using
the expressions from `prometheus/alert.rules.yml` — they paste straight in.

### How do I change alert thresholds?

Edit `prometheus/alert.rules.yml` and restart Prometheus:

```bash
sudo docker compose restart prometheus
```

## Operating

### How do I check SD health without opening a browser?

```bash
./status.sh
```

### How do I run a scan right now instead of waiting for cron?

```bash
sudo ./scripts/sd-health-collector.sh quick   # runs in under a second
sudo ./scripts/sd-health-collector.sh deep    # full card read, ~15 min per 32 GB
```

### Is the deep scan safe to run on a live system?

Yes. It uses `badblocks` in read-only mode, which is safe on a mounted filesystem — it
reads every block and counts the ones that can't be read. It never writes. The cost is
I/O time, not risk, which is why it's scheduled weekly rather than continuously.

### `./status.sh` says no metrics found

The collector hasn't run yet. Run it once by hand, then check again:

```bash
sudo ./scripts/sd-health-collector.sh quick
./status.sh
```

### The dashboard is empty

Check node_exporter is up and publishing:

```bash
curl -s localhost:9100/metrics | grep sdhealth
```

If that returns nothing, re-run `./setup.sh`.

### I'm not getting alert emails

Gmail requires an App Password, not your account password. Check Alertmanager's own view
at `http://<pi-ip>:9093`. Remember Alertmanager is local mode only.

### The deep scan never ran

It waits for its cron slot (default Sunday 03:00). Force one with
`sudo ./scripts/sd-health-collector.sh deep`.

### How do I uninstall?

```bash
./deploy.sh uninstall.yml -e confirm=true   # fleet
./uninstall.sh                              # single Pi
```

## Metrics & interpretation

### What metrics does it expose?

| Metric | Meaning | Survives reboot |
|---|---|---|
| `sdhealth_dmesg_mmc_errors` | mmc controller error/timeout lines in the kernel log | No |
| `sdhealth_filesystem_errors` | ext4's error count from the superblock, via `tune2fs` | Yes |
| `sdhealth_rootfs_read_only` | `1` when `/` is mounted read-only | n/a |
| `sdhealth_bad_blocks_dmesg` | block-layer I/O error mentions in the kernel log | No |
| `sdhealth_bad_blocks_scan` | unreadable blocks found by the deep scan | Yes |
| `sdhealth_boot_time_seconds` | Unix timestamp the system booted | n/a |
| `sdhealth_bad_blocks_scan_timestamp_seconds` | when the deep scan last ran | Yes |
| `sdhealth_collector_last_run_timestamp_seconds` | when the collector last ran | Yes |

### Which metric actually means "replace the card"?

`sdhealth_bad_blocks_scan` is the ground truth. Healthy cards — even old ones — report
**zero**. SD cards remap failing blocks internally until they run out of spares, so by
the time unreadable blocks surface, the card is at the end of its life. Any non-zero
value: replace it.

`sdhealth_filesystem_errors` non-zero means real corruption has already happened: back
up immediately, then run `fsck` (easiest from another machine with the card in a USB
reader).

### Why did my error counter drop to zero on its own?

The dmesg-based counters (`sdhealth_dmesg_mmc_errors`, `sdhealth_bad_blocks_dmesg`) read
the kernel ring buffer, so they reset on reboot. That's what
`sdhealth_boot_time_seconds` is for — it tells you whether a counter dropped because the
card improved (it didn't) or because the Pi restarted. Watch the trend, not the absolute
number.

### A few mmc errors showed up. Is my card dying?

Not necessarily. Occasional mmc errors can be a marginal power supply or a badly seated
card — the mmc subsystem drives the SD slot, so errors mean the Pi and card are having
trouble talking, which isn't always the card's fault. A *steadily climbing* count is the
signal that matters.

### What alerts ship by default?

| Alert | Fires when | Severity |
|---|---|---|
| `SDCardFilesystemErrors` | ext4 records any filesystem error | critical |
| `SDCardRootfsReadOnly` | `/` is mounted read-only | critical |
| `SDCardMMCErrorsHigh` | more than 5 mmc errors in the kernel log for 5+ min | warning |
| `SDCardBadBlocksDetected` | the deep scan finds any unreadable block | critical |
| `SDHealthCollectorStale` | no metrics collected for 15+ min (the monitor itself broke) | warning |

`SDHealthCollectorStale` exists because a frozen metric looks exactly like a healthy one.

## Compatibility

### What are the requirements?

- A Raspberry Pi (any model) running Raspberry Pi OS or another Debian-based distro
- Root filesystem on **ext4** (the Raspberry Pi OS default)
- Internet access for the install
- Local mode additionally wants ~1 GB free RAM for Prometheus + Grafana

### Will it work on a Pi Zero?

Use cloud mode. Local mode's Docker stack is tight on a Pi Zero; Alloy is a small agent
and runs fine.

### Does it work on btrfs, XFS, or an SSD?

Partially. `sdhealth_filesystem_errors` reads ext4's superblock via `tune2fs`, so it
requires ext4 on `/`. The mmc, dmesg, and badblocks metrics don't depend on the
filesystem, but the mmc counters are specific to the SD card interface and won't be
meaningful for a USB/NVMe boot device.

### Can I point it at my existing Prometheus or Grafana?

Yes. The collector writes node_exporter textfile metrics at
`/var/lib/prometheus/node-exporter`, so any Prometheus can scrape the Pi on port 9100.
Use `prometheus/alert.rules.yml` for the alerts and import
`grafana/dashboards/sd-health.json` for the dashboard.

### Can it run without internet?

The install needs internet. Afterwards it can run offline, but you'll need an
alternative alerting path, since email requires reaching an SMTP server.
