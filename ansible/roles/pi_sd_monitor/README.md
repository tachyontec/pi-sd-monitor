# pi_sd_monitor

[![CI](https://github.com/tachyontec/pi-sd-monitor/actions/workflows/ci.yml/badge.svg)](https://github.com/tachyontec/pi-sd-monitor/actions/workflows/ci.yml)
[![Ansible Galaxy](https://img.shields.io/badge/galaxy-tachyontec.pi__sd__monitor-660198)](https://galaxy.ansible.com/ui/repo/published/tachyontec/pi_sd_monitor/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://github.com/tachyontec/pi-sd-monitor/blob/main/LICENSE)

**Catch a dying Raspberry Pi SD card before it takes the whole box down.**

The role installs a health collector plus `node_exporter` on every target host, then
either stands up a local Docker monitoring stack (Prometheus + Alertmanager + Grafana) or
ships metrics to Grafana Cloud through Grafana Alloy. Both paths land on the same
dashboard:

![SD Card Health dashboard](https://raw.githubusercontent.com/tachyontec/pi-sd-monitor/main/grafana/dashboards/demo.png)

## Quick start

```yaml
- name: Monitor SD card health
  hosts: raspberry_pis
  become: true
  roles:
    - tachyontec.pi_sd_monitor.pi_sd_monitor
```

No variables required — that gives you the local Docker stack on `http://<pi-ip>:3000`
(login `admin` / `admin`). Everything below is optional tuning.

New here? The [collection README](https://github.com/tachyontec/pi-sd-monitor/tree/main/ansible#readme)
has the full quick start, and the [project README](https://github.com/tachyontec/pi-sd-monitor#readme)
explains what every metric means.

## Requirements

- Ansible 2.15 or newer
- Debian (bullseye/bookworm) or Ubuntu (jammy/noble) targets, `become: true`
- Local mode only: Docker and the Compose plugin available on the target host

## Role Variables

All variables are defined in `defaults/main.yml`.

| Variable | Default | Description |
| --- | --- | --- |
| `pi_sd_monitor_mode` | `local` | `local` (Docker stack on the Pi) or `cloud` (Grafana Cloud via Alloy). Usually set per host in the inventory. |
| `pi_sd_monitor_install_dir` | `/opt/pi-sd-monitor` | Where `docker-compose.yml` and rendered configs are deployed. |
| `pi_sd_monitor_textfile_dir` | `/var/lib/prometheus/node-exporter` | Textfile collector directory that `node_exporter` reads. |
| `pi_sd_monitor_cron_file` | `/etc/cron.d/sd-health-monitor` | Cron file holding the collector schedules. |
| `pi_sd_monitor_quick_cron` | every 5 minutes | Schedule for the quick scan (`ansible.builtin.cron` fields). |
| `pi_sd_monitor_deep_cron` | Sundays at 03:00 | Schedule for the deep `badblocks` scan. |
| `pi_sd_monitor_check_ports` | `true` | Preflight check that fails fast on port conflicts with pre-existing services. |

### Ports

| Variable | Default |
| --- | --- |
| `pi_sd_monitor_node_exporter_port` | `9100` |
| `pi_sd_monitor_prometheus_port` | `9090` |
| `pi_sd_monitor_alertmanager_port` | `9093` |
| `pi_sd_monitor_grafana_port` | `3000` |
| `pi_sd_monitor_alloy_http_port` | `12345` |

Override these per host when a Pi already runs its own Prometheus, Alertmanager,
Grafana or Alloy. `pi_sd_monitor_check_ports` fails the run early when one of
those ports is held by a foreign process.

`node_exporter` is handled separately, because Debian packages it as a single
shared service. If an OS-packaged `prometheus-node-exporter` is already running
and was not configured by this role, the role leaves it untouched and installs
its own `pi-sd-monitor-node-exporter` unit (textfile collector only) instead —
in which case set `pi_sd_monitor_node_exporter_port` to a free port for that
host, since the default `9100` is the one the existing instance is using.

### Local mode

| Variable | Default | Description |
| --- | --- | --- |
| `pi_sd_monitor_grafana_admin_password` | `admin` | Grafana admin password. Change this. |

Optional email alerting via Alertmanager:
`pi_sd_monitor_smtp_host` (`smtp.gmail.com`), `pi_sd_monitor_smtp_port` (`587`),
`pi_sd_monitor_smtp_user`, `pi_sd_monitor_smtp_pass`,
`pi_sd_monitor_alert_email_to`. Alerting stays off while
`pi_sd_monitor_alert_email_to` is empty.

### Cloud mode

| Variable | Default | Description |
| --- | --- | --- |
| `pi_sd_monitor_grafana_cloud_url` | `""` | Prometheus remote-write endpoint of your Grafana Cloud stack. |
| `pi_sd_monitor_grafana_cloud_user` | `""` | Grafana Cloud instance ID / username. |
| `pi_sd_monitor_grafana_cloud_api_key` | `""` | Grafana Cloud API token. Keep it in Ansible Vault. |

## Dependencies

None.

## Example Playbook

```yaml
- name: Install pi-sd-monitor
  hosts: raspberry_pis
  become: true
  roles:
    - role: tachyontec.pi_sd_monitor.pi_sd_monitor
      vars:
        pi_sd_monitor_mode: local
        pi_sd_monitor_grafana_admin_password: "{{ vault_grafana_admin_password }}"
```

Cloud mode:

```yaml
- name: Ship SD health metrics to Grafana Cloud
  hosts: raspberry_pis
  become: true
  roles:
    - role: tachyontec.pi_sd_monitor.pi_sd_monitor
      vars:
        pi_sd_monitor_mode: cloud
        pi_sd_monitor_grafana_cloud_url: "{{ vault_grafana_cloud_url }}"
        pi_sd_monitor_grafana_cloud_user: "{{ vault_grafana_cloud_user }}"
        pi_sd_monitor_grafana_cloud_api_key: "{{ vault_grafana_cloud_api_key }}"
```

## Testing

Every push runs `ansible-lint` plus a Molecule scenario that converges twice, so the role
is verified idempotent on each change. Run it locally with `molecule test` from this
directory.

## License

MIT

## Author Information

[tachyontec](https://github.com/tachyontec) — https://github.com/tachyontec/pi-sd-monitor
