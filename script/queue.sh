#!/bin/bash
# Runs a build or a test run when this Mac has room for it.
#
#   ./script/queue.sh <command> [argument...]
#
# Several checkouts and projects are often built on one Mac at the same time. All commands that go
# through this script take turns, whichever checkout they come from, and each one waits while other
# programs keep the computer busy. It runs at low priority, so that the person in front of the
# computer does not notice it. mac_test.sh and ios_test.sh use it by themselves. CI does not wait.
#
#   BUILD_QUEUE_PLACES=2   how many commands may run at the same time (default 1)
#   BUILD_QUEUE_PATIENCE=600   seconds to wait for a busy computer before starting anyway
set -euo pipefail

if [[ $# -eq 0 || "$1" == --help ]]; then sed -n '2,13s/^# \{0,1\}//p' "$0"; exit 0; fi
# A command that has a place already gives it to the commands it starts.
if [[ -n "${CI:-}" || -n "${BUILD_QUEUE_HELD:-}" ]]; then exec "$@"; fi

folder="$HOME/Library/Caches/build-queue"
mkdir -p "$folder"
say() { echo "queue: $*" >&2; }

free_gigabytes=$(($(df -k "$PWD" | awk 'NR == 2 { print $4 }') / 1048576))
if ((free_gigabytes < 8)); then
  say "only $free_gigabytes GB are free on this disk. Make room before building."
  exit 1
fi

# The place is a lock on an open file, so it is free again as soon as the command has ended,
# also when it was killed.
waiting_since=$SECONDS
told=
while true; do
  for ((place = 1; place <= ${BUILD_QUEUE_PLACES:-1}; place++)); do
    exec 9>>"$folder/$place"
    if lockf -s -t 0 9; then break 2; fi
  done
  if [[ -z "$told" ]]; then say "waiting for: $(cat "$folder/running" 2>/dev/null || echo another command)"; told=1; fi
  sleep 3
done

# One and a half waiting programs for each core still leave the computer responsive. A memory
# pressure of 4 is what the system calls critical.
is_busy() {
  sysctl -n vm.loadavg hw.ncpu kern.memorystatus_vm_pressure_level | tr '\n' ' ' \
    | awk '{ exit !($2 > $6 * 1.5 || $7 >= 4) }'
}
busy_since=$SECONDS
told=
while is_busy && ((SECONDS - busy_since < ${BUILD_QUEUE_PATIENCE:-600})); do
  if [[ -z "$told" ]]; then say "waiting for other programs, load $(sysctl -n vm.loadavg)"; told=1; fi
  sleep 10
done

if ((SECONDS - waiting_since > 5)); then say "starting after $((SECONDS - waiting_since)) seconds"; fi
echo "$(basename "$1") in $PWD" > "$folder/running"
export BUILD_QUEUE_HELD=1
status=0
nice -n 15 "$@" 9>&- || status=$?
exit "$status"
