#!/bin/bash
# Records what is using CPU when any single process has been above THRESHOLD percent. Intended to run every minute
# from cron so the next sustained CPU spike can be diagnosed after the fact.
#
# Output is appended to ../log/hot_processes.log. If rbspy is installed, a Ruby stack snapshot is taken of each hot
# process, which shows the code a stuck Puma worker or rake task is running.
THRESHOLD=${THRESHOLD:-80}
# Processes younger than this many seconds are ignored, to skip short bursts.
MIN_AGE=${MIN_AGE:-30}
cd "$(dirname "$0")" || exit 1
LOG=../log/hot_processes.log

# pcpu from ps is averaged over the process lifetime, so use top for the current rate.
HOT=$(top -b -n 2 -d 5 -w 512 | awk -v t="$THRESHOLD" '/^top -/ { n++ } n == 2 && $1 ~ /^[0-9]+$/ && $9 + 0 >= t { print $1 }')
[ -z "$HOT" ] && exit 0
# This also drops processes that have exited since top sampled them.
HOT=$(ps -o pid=,etimes= -p "$(echo $HOT | tr ' ' ',')" | awk -v m="$MIN_AGE" '$2 >= m { print $1 }')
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
  if command -v rbspy >/dev/null; then
    for pid in $HOT; do
      echo "--- rbspy snapshot $pid"
      timeout 10 rbspy snapshot --pid "$pid" 2>&1 | head -60
    done
  fi
} >> $LOG 2>&1
