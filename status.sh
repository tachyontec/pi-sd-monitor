#!/usr/bin/env bash
#
# Show current SD card health in the terminal — no Grafana needed.
# Reads the metrics files the collector writes, so it works without root.

set -uo pipefail

# shellcheck source=scripts/common.sh
source "$(dirname "$0")/scripts/common.sh"

QUICK_FILE="$TEXTFILE_DIR/sd_health_quick.prom"
DEEP_FILE="$TEXTFILE_DIR/sd_health_deep.prom"

metric() {
  # metric <file> <name> — print the last value of a metric, or "?" if absent
  local file="$1" name="$2" v
  v="$(grep -E "^${name}(\{[^}]*\})? " "$file" 2>/dev/null | tail -n1 | awk '{print $NF}')"
  echo "${v:-?}"
}

echo
echo "  SD Card Health — $(hostname) — $(date '+%Y-%m-%d %H:%M')"
echo "  ------------------------------------------------------"

if [[ ! -f "$QUICK_FILE" ]]; then
  fail "No metrics found at $QUICK_FILE"
  echo
  echo "  The collector hasn't run yet. Either run ./setup.sh, or trigger it manually:"
  echo "    sudo ./scripts/sd-health-collector.sh quick"
  echo
  exit 1
fi

fs_errors="$(metric "$QUICK_FILE" sdhealth_filesystem_errors)"
read_only="$(metric "$QUICK_FILE" sdhealth_rootfs_read_only)"
mmc_errors="$(metric "$QUICK_FILE" sdhealth_dmesg_mmc_errors)"
io_errors="$(metric "$QUICK_FILE" sdhealth_bad_blocks_dmesg)"
last_quick="$(metric "$QUICK_FILE" sdhealth_collector_last_run_timestamp_seconds)"

now="$(date +%s)"
overall_ok=1

# Filesystem errors
if [[ "$fs_errors" == "0" ]]; then
  ok "Filesystem errors:      0"
else
  fail "Filesystem errors:      $fs_errors  — corruption recorded, back up now"
  overall_ok=0
fi

# Read-only rootfs
if [[ "$read_only" == "0" ]]; then
  ok "Root filesystem:        writable"
else
  fail "Root filesystem:        READ-ONLY — the kernel detected fatal storage errors"
  overall_ok=0
fi

# MMC errors
if [[ "$mmc_errors" == "0" ]]; then
  ok "MMC controller errors:  0"
elif [[ "$mmc_errors" =~ ^[0-9]+$ && "$mmc_errors" -le 5 ]]; then
  warn "MMC controller errors:  $mmc_errors  (a few can be noise; watch the trend)"
else
  fail "MMC controller errors:  $mmc_errors  — SD interface is struggling"
  overall_ok=0
fi

# I/O error lines
if [[ "$io_errors" == "0" ]]; then
  ok "I/O error lines:        0"
else
  warn "I/O error lines:        $io_errors  (block-layer errors in kernel log)"
fi

# Deep scan
if [[ -f "$DEEP_FILE" ]]; then
  bad_blocks="$(metric "$DEEP_FILE" sdhealth_bad_blocks_scan)"
  scan_ts="$(metric "$DEEP_FILE" sdhealth_bad_blocks_scan_timestamp_seconds)"
  if [[ "$scan_ts" =~ ^[0-9]+$ ]]; then
    scan_age_days=$(( (now - scan_ts) / 86400 ))
    scan_when="${scan_age_days}d ago"
  else
    scan_when="unknown"
  fi
  if [[ "$bad_blocks" == "0" ]]; then
    ok "Bad blocks (deep scan): 0  (last scan: $scan_when)"
  else
    fail "Bad blocks (deep scan): $bad_blocks  — replace the card (last scan: $scan_when)"
    overall_ok=0
  fi
else
  warn "Bad blocks (deep scan): no scan yet (default schedule: weekly Sun 03:00)"
fi

# Collector freshness
if [[ "$last_quick" =~ ^[0-9]+$ ]]; then
  age=$(( now - last_quick ))
  if (( age < 900 )); then
    ok "Collector heartbeat:    ${age}s ago"
  else
    fail "Collector heartbeat:    $((age / 60)) min ago — metrics are STALE, check cron"
    overall_ok=0
  fi
fi

echo
if (( overall_ok )); then
  echo -e "  Overall: \033[1;32mHEALTHY\033[0m"
else
  echo -e "  Overall: \033[1;31mATTENTION NEEDED\033[0m"
fi
echo
