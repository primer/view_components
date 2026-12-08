#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../script/lib/lookbook.sh"

# Reattaching to a codespace leaves a ready Lookbook server alone.
if lookbook_ready; then
  echo "Lookbook is already running at http://localhost:4000/lookbook/"
  exit 0
fi

lockfile=$(git rev-parse --git-path lookbook-start.lock)
exec 9>"$lockfile"
status=0
lookbook_acquire_lock || status=$?
if [ "$status" -ne 0 ]; then
  if [ "$status" -eq 99 ] && lookbook_ready; then
    echo "Lookbook is already running at http://localhost:4000/lookbook/"
    exit 0
  fi
  exit "$status"
fi

if lookbook_ready; then
  echo "Lookbook is already running at http://localhost:4000/lookbook/"
  exit 0
fi

if lookbook_port_occupied && ! lookbook_rails_ready; then
  echo "Port 4000 is in use by a service that is not Primer ViewComponents." >&2
  exit 1
fi

mkdir -p "$LOOKBOOK_ROOT/log"
nohup setsid env LOOKBOOK_START_LOCK_HELD=1 script/dev >>"$LOOKBOOK_ROOT/log/codespaces-lookbook.log" 2>&1 </dev/null &
server_pid=$!

status=0
lookbook_wait_for_server "$server_pid" || status=$?
if [ "$status" -ne 0 ]; then
  if kill -0 "$server_pid" 2>/dev/null; then
    kill -TERM "$server_pid"
    wait "$server_pid" || true
  fi
  exit "$status"
fi

flock -u 9
echo "Lookbook is running at http://localhost:4000/lookbook/"
