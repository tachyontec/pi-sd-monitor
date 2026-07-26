# Changelog

## 1.0.0

Initial release.

- `pi_sd_monitor` role: SD card health collector + `node_exporter` on every target
  host, with a per-host `local` (Docker: Prometheus + Alertmanager + Grafana) or
  `cloud` (Grafana Alloy → Grafana Cloud) mode.
- Preflight port check that fails fast on conflicts with pre-existing services,
  and coexistence handling for an OS-packaged `prometheus-node-exporter`.
- `community.docker` / `community.general` declared as collection `dependencies`,
  kept in sync with `requirements.yml`.
