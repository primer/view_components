#!/bin/bash

set -euo pipefail

if [ -z "${PRIMER_DEV_CONTAINER:-}" ] || [ -n "${CI:-}" ]; then
  exit 0
fi

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../script/lib/lookbook.sh"

lockfile=$(git rev-parse --git-path lookbook-start.lock)
exec 9>"$lockfile"
lookbook_acquire_lock

# Check readiness under the lock so shutdown cannot race with this check.
if lookbook_ready; then
  echo "Lookbook is already running at http://localhost:4000/lookbook/"
  exit 0
fi

if lookbook_port_occupied && ! lookbook_rails_ready; then
  echo "Port 4000 is in use by a service that is not Primer ViewComponents." >&2
  exit 1
fi

mkdir -p "$LOOKBOOK_ROOT/log"
log_file="$LOOKBOOK_ROOT/log/codespaces-lookbook.log"
nohup setsid env LOOKBOOK_START_LOCK_HELD=1 script/dev >>"$log_file" 2>&1 </dev/null &
server_pid=$!
exec 9>&-

attached_server_ready() (
  exec 9>"$lockfile"
  lookbook_try_lock && lookbook_ready
)

status=0
lookbook_wait_for "$server_pid" attached_server_ready Lookbook || status=$?
if [ "$status" -ne 0 ]; then
  echo "See $log_file for Lookbook startup logs." >&2
  if kill -0 "$server_pid" 2>/dev/null; then
    kill -TERM "$server_pid" 2>/dev/null || true
    wait "$server_pid" || true
  fi
  exit "$status"
fi

echo "Lookbook is running at http://localhost:4000/lookbook/"
