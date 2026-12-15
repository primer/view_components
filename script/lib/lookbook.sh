#!/bin/bash

LOOKBOOK_LIBRARY_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LOOKBOOK_ROOT="${LOOKBOOK_ROOT:-$(cd -- "$LOOKBOOK_LIBRARY_DIR/../.." && pwd)}"
LOOKBOOK_PORT="${LOOKBOOK_PORT:-4000}"
LOOKBOOK_HEALTH_URL="http://127.0.0.1:$LOOKBOOK_PORT/healthz/primer-view-components"
LOOKBOOK_HEALTH_BODY="primer-view-components"
LOOKBOOK_CSS_READY_FILE="$LOOKBOOK_ROOT/demo/tmp/pids/css-ready"

lookbook_rails_ready() {
  local response
  response=$(curl --silent --noproxy 127.0.0.1 --max-time 2 --write-out '\n%{http_code}' "$LOOKBOOK_HEALTH_URL") || return 1
  [ "$response" = "$LOOKBOOK_HEALTH_BODY"$'\n200' ]
}

lookbook_assets_ready() {
  local css_pid
  curl --fail --silent --noproxy localhost --output /dev/null --max-time 2 http://localhost:3036/vite-dev/@vite/client &&
    [ -s "$LOOKBOOK_ROOT/demo/app/assets/builds/application.css" ] &&
    [ -f "$LOOKBOOK_CSS_READY_FILE" ] &&
    read -r css_pid < "$LOOKBOOK_CSS_READY_FILE" &&
    [[ "$css_pid" =~ ^[1-9][0-9]*$ ]] &&
    kill -0 "$css_pid" 2>/dev/null
}

lookbook_ready() {
  lookbook_rails_ready && lookbook_assets_ready
}

lookbook_port_occupied() {
  (exec 8<>"/dev/tcp/127.0.0.1/$LOOKBOOK_PORT") >/dev/null 2>&1
}

lookbook_try_lock() {
  local status=0
  flock -n -E 99 9 || status=$?
  if [ "$status" -eq 0 ] || [ "$status" -eq 99 ]; then
    return "$status"
  fi

  echo "Could not acquire the Lookbook startup lock." >&2
  return "$status"
}

lookbook_acquire_lock() {
  local deadline=$((SECONDS + ${1:-300}))
  while true; do
    local status=0
    lookbook_try_lock || status=$?
    if [ "$status" -eq 0 ]; then
      return 0
    fi
    if [ "$status" -ne 99 ]; then
      return "$status"
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "Timed out waiting for the Lookbook startup lock." >&2
      return 1
    fi
    sleep 0.2
  done
}

lookbook_wait_for() {
  local pid=$1
  local probe=$2
  local label=$3
  local deadline=$((SECONDS + ${4:-300}))
  while true; do
    if "$probe"; then
      return 0
    fi
    if [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; then
      local status=0
      wait "$pid" || status=$?
      echo "$label exited before it became ready." >&2
      if [ "$status" -eq 0 ]; then
        status=1
      fi
      return "$status"
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "Timed out waiting for $label to become ready." >&2
      return 1
    fi
    sleep 0.2
  done
}

lookbook_wait_for_assets() {
  lookbook_wait_for "${2:-}" lookbook_assets_ready "Lookbook assets" "${1:-300}"
}

lookbook_wait_for_server() {
  lookbook_wait_for "$1" lookbook_ready Lookbook "${2:-300}"
}
