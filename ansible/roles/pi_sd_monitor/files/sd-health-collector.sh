#!/usr/bin/env bash
#
# sd-health-collector.sh — collects SD card health signals and writes them as
# Prometheus metrics for node_exporter's textfile collector.
#
# Usage:
#   sd-health-collector.sh quick   # cheap checks, safe to run every few minutes
#   sd-health-collector.sh deep    # real badblocks scan, slow — run weekly/monthly
#
# Must run as root: dmesg is root-restricted on modern Raspberry Pi OS, and
# badblocks needs raw block-device read access. setup.sh installs the cron
# entries in /etc/cron.d so this happens automatically.
#
# Env overrides:
#   TEXTFILE_DIR   directory node_exporter's textfile collector reads
#                  (default: /var/lib/prometheus/node-exporter — the built-in
#                  textfile directory of the Debian/Ubuntu/Raspberry Pi OS
#                  prometheus-node-exporter package, no flags required)

set -u
set -o pipefail

# cron's default PATH lacks /usr/sbin, where tune2fs and badblocks live —
# without this they'd be silently skipped when run from the cron jobs.
export PATH="/usr/sbin:/sbin:$PATH"

MODE="${1:-}"
TEXTFILE_DIR="${TEXTFILE_DIR:-/var/lib/prometheus/node-exporter}"

if [[ "$MODE" != "quick" && "$MODE" != "deep" ]]; then
  echo "Usage: $0 {quick|deep}" >&2
  exit 1
fi

mkdir -p "$TEXTFILE_DIR" 2>/dev/null || true

# Root device (e.g. /dev/mmcblk0p2) and its parent disk (e.g. /dev/mmcblk0).
root_device="$(findmnt -no SOURCE / 2>/dev/null || true)"
parent_disk=""
if [[ -n "$root_device" && -b "$root_device" ]]; then
  pkname="$(lsblk -no PKNAME "$root_device" 2>/dev/null | head -n1 || true)"
  if [[ -n "$pkname" ]]; then
    parent_disk="/dev/$pkname"
  fi
fi

write_metric() {
  # write_metric <name> <help> <value> [labels]  — all metrics are gauges
  local name="$1" help="$2" value="$3" labels="${4:-}"
  {
    echo "# HELP $name $help"
    echo "# TYPE $name gauge"
    if [[ -n "$labels" ]]; then
      echo "${name}{${labels}} ${value}"
    else
      echo "${name} ${value}"
    fi
  } >>"$OUT_TMP"
}

run_quick() {
  OUT_FILE="$TEXTFILE_DIR/sd_health_quick.prom"
  OUT_TMP="$(mktemp "${OUT_FILE}.XXXXXX")"

  # 1. mmc controller errors in the kernel log (SD card interface problems:
  #    CRC errors, timeouts, voltage issues). Pattern is mmc-specific and
  #    deliberately disjoint from the bad-block pattern below.
  local mmc_errors=0
  if command -v dmesg >/dev/null 2>&1; then
    mmc_errors="$(dmesg 2>/dev/null | grep -cE 'mmc[0-9]+: .*(error|timeout|fail)' || true)"
  fi
  write_metric "sdhealth_dmesg_mmc_errors" \
    "Number of mmc controller error/timeout lines in the kernel ring buffer. Resets on reboot." \
    "${mmc_errors:-0}"

  # 2. filesystem error count via tune2fs (meaningful on ext2/3/4 roots,
  #    which is what Raspberry Pi OS uses)
  local fs_errors=""
  if [[ -n "$root_device" ]] && command -v tune2fs >/dev/null 2>&1; then
    # e2fsprogs prints "FS Error count: N" — and omits the line entirely when
    # the count is 0, so an empty match correctly falls back to 0 below.
    fs_errors="$(tune2fs -l "$root_device" 2>/dev/null | awk -F':[ \t]*' 'tolower($1) ~ /error count/ {print $2}')"
  fi
  write_metric "sdhealth_filesystem_errors" \
    "Filesystem error count recorded in the ext4 superblock (tune2fs). Persists across reboots until fsck resets it. 0 means clean." \
    "${fs_errors:-0}"

  # 3. root filesystem read-only detection — the kernel remounts / read-only
  #    after fatal storage I/O errors, so this is the "it's happening now" signal
  local read_only=0
  if findmnt -no OPTIONS / 2>/dev/null | tr ',' '\n' | grep -qx "ro"; then
    read_only=1
  fi
  write_metric "sdhealth_rootfs_read_only" \
    "Whether / is currently mounted read-only (1=yes). The kernel does this automatically after fatal storage errors." \
    "$read_only"

  # 4. quick bad-block proxy: block-layer I/O error lines in the kernel log.
  #    Disjoint from the mmc pattern above (this is the block layer, that is
  #    the card interface).
  local bad_blocks_dmesg=0
  if command -v dmesg >/dev/null 2>&1; then
    bad_blocks_dmesg="$(dmesg 2>/dev/null | grep -icE 'i/o error|bad block|blk_update_request.*error|buffer i/o' || true)"
  fi
  write_metric "sdhealth_bad_blocks_dmesg" \
    "Quick proxy: count of block-layer I/O error / bad-block lines in the kernel ring buffer. Cheap heuristic, not a scan. Resets on reboot." \
    "${bad_blocks_dmesg:-0}"

  # 5. system boot time, derived from /proc/uptime rather than node_exporter's
  #    boottime collector — this way it's available even in "dedicated" mode,
  #    where that collector is disabled (see node_exporter.yml).
  local boot_time=""
  if [[ -r /proc/uptime ]]; then
    boot_time="$(( $(date +%s) - $(cut -d. -f1 /proc/uptime) ))"
  fi
  write_metric "sdhealth_boot_time_seconds" \
    "Unix timestamp the system booted, derived from /proc/uptime. Resets on reboot." \
    "${boot_time:-0}"

  # 6. heartbeat for staleness alerting
  write_metric "sdhealth_collector_last_run_timestamp_seconds" \
    "Unix timestamp of the last successful collector run for this mode. Used to alert if collection stops." \
    "$(date +%s)" 'mode="quick"'

  mv "$OUT_TMP" "$OUT_FILE"
  chmod 644 "$OUT_FILE"
}

run_deep() {
  OUT_FILE="$TEXTFILE_DIR/sd_health_deep.prom"
  OUT_TMP="$(mktemp "${OUT_FILE}.XXXXXX")"

  # Real, non-destructive, read-only badblocks scan. Safe on a mounted
  # filesystem (it only reads), but it reads every block sequentially, so it
  # takes minutes on a typical card and adds I/O load. Run it rarely (the
  # default schedule is weekly at 3am).
  local bad_count=""
  if [[ -n "$parent_disk" && -b "$parent_disk" ]] && command -v badblocks >/dev/null 2>&1; then
    local bb_out
    bb_out="$(mktemp)"
    if badblocks -o "$bb_out" "$parent_disk" >/dev/null 2>&1; then
      bad_count="$(wc -l <"$bb_out" | tr -d ' ')"
    fi
    rm -f "$bb_out"
  fi
  write_metric "sdhealth_bad_blocks_scan" \
    "Number of unreadable blocks found by the last full read-only badblocks scan. Any value above 0 means the card is failing." \
    "${bad_count:-0}"

  write_metric "sdhealth_bad_blocks_scan_timestamp_seconds" \
    "Unix timestamp the last deep badblocks scan completed." \
    "$(date +%s)"

  write_metric "sdhealth_collector_last_run_timestamp_seconds" \
    "Unix timestamp of the last successful collector run for this mode. Used to alert if collection stops." \
    "$(date +%s)" 'mode="deep"'

  mv "$OUT_TMP" "$OUT_FILE"
  chmod 644 "$OUT_FILE"
}

case "$MODE" in
  quick) run_quick ;;
  deep) run_deep ;;
esac
