#!/bin/bash
# Runs a command that keeps a Mac busy for minutes, such as a build or the whole test suite, so that
# other work on it goes on.
#
#   ./script/heavy.sh <command> [argument...]
#
# One such command runs at a time on this Mac, whichever checkout or project starts it here, and it
# has a low priority. A second one waits. So does the first, for up to ten minutes, while other
# programs keep the computer busy. The test scripts start themselves through this one. On a CI
# machine it only runs the command.
set -euo pipefail
[[ $# -gt 0 ]] || { echo "usage: heavy.sh <command> [argument...]" >&2; exit 2; }
if [[ -n "${CI:-}" || -n "${HEAVY_LOCK_HELD:-}" ]]; then exec "$@"; fi

free_gigabytes=$(($(df -k "$PWD" | awk 'NR == 2 { print $4 }') / 1048576))
if ((free_gigabytes < 8)); then
  echo "heavy.sh: only $free_gigabytes GB are free on this disk. Make room before building." >&2
  exit 1
fi

# Less than a quarter of the processors is idle for three seconds. The load average does not show
# this: it stays high for minutes after the work has ended. A memory pressure of 4 is what the
# system calls critical.
is_busy() {
  (($(iostat -n 0 -w 3 -c 2 | awk 'END { print $3 }') < 25)) \
    || (($(sysctl -n kern.memorystatus_vm_pressure_level) >= 4))
}
for ((tries = 0; tries < 60; tries++)); do
  is_busy || break
  if ((tries == 0)); then echo "heavy.sh: waiting for other programs, the processors are busy" >&2; fi
  sleep 7
done

# Other projects on this Mac use the same two files, so their names stay as they are.
folder="$(getconf DARWIN_USER_TEMP_DIR)"
lock="$folder/heavy-build.lock"
holder="$folder/heavy-build.holder"
export HEAVY_LOCK_HELD=1
if ! lockf -k -s -t 0 "$lock" true; then
  echo "heavy.sh: waiting for: $(cat "$holder" 2>/dev/null || echo "another heavy command")" >&2
fi
# The lock is free again when the command ends, however it ends.
exec lockf -k "$lock" bash -c 'printf "%s (process %s, since %s)\n" "$2" "$$" "$(date +%H:%M)" > "$1"
  shift 2; exec nice -n 15 "$@"' heavy "$holder" "$PWD: $*" "$@"
