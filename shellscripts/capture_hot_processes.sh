#!/bin/bash
# Records processes above THRESHOLD percent and emails administrators when Puma is hot.
# Intended to run every minute from cron.
#
# Output is appended to ../log/hot_processes.log.
THRESHOLD=${THRESHOLD:-50}
# Processes younger than this many seconds are ignored, to skip short bursts.
MIN_AGE=${MIN_AGE:-30}
cd "$(dirname "$0")" || exit 1
LOG=../log/hot_processes.log
set -o pipefail

if [[ ! "$THRESHOLD" =~ ^[0-9]+([.][0-9]+)?$ ]]; then
  echo "Invalid CPU threshold: $THRESHOLD" >&2
  exit 1
fi

# pcpu from ps is averaged over the process lifetime, so use top for the current rate.
if ! HOT=$(LC_ALL=C top -b -n 2 -d 5 -w 512 | awk -v t="$THRESHOLD" '/^top -/ { n++ } n == 2 && $1 ~ /^[0-9]+$/ && $9 + 0 > t { print $1 }'); then
  echo "Failed to sample CPU usage" >&2
  exit 1
fi
# This also drops processes that have exited since top sampled them.
if [ -n "$HOT" ]; then
  if ! HOT=$(ps -eo pid=,etimes= | awk -v pids="$HOT" -v m="$MIN_AGE" 'BEGIN { n = split(pids, a); for (i = 1; i <= n; i++) hot[a[i]] = 1 } $1 in hot && $2 >= m { print $1 }'); then
    echo "Failed to check process ages" >&2
    exit 1
  fi
fi

[ -z "$HOT" ] && exit 0

{
  echo "=== $(date -u +%FT%TZ) hot pids: $(echo $HOT)"
  uptime
  ps -o pid,ppid,lstart,etime,pcpu,stat,nlwp,cmd -p "$(echo $HOT | tr ' ' ',')"
  echo "--- top consumers"
  ps -eo pid,ppid,etime,pcpu,pmem,stat,cmd --sort=-pcpu | head -15
  echo "--- puma stats"
  curl -s -m 3 "http://127.0.0.1:9293/stats?token=${PUMA_CONTROL_TOKEN}" 2>/dev/null
  echo
} >> $LOG 2>&1

PUMA_PIDS=()
for pid in $HOT; do
  command=$(ps -p "$pid" -o args=) || continue
  case "$command" in
    puma|puma\ *|puma:*) PUMA_PIDS+=("$pid") ;;
  esac
done

if ((${#PUMA_PIDS[@]})); then
  if ! (cd .. && bin/rails runner runnerscripts/hot_process_alert.rb "$THRESHOLD" "${PUMA_PIDS[@]}") >> "$LOG" 2>&1; then
    echo "$(date -u +%FT%TZ) Failed to enqueue high-CPU Puma alert" | tee -a "$LOG" >&2
    exit 1
  fi
fi
