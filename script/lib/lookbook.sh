#!/bin/bash

LOOKBOOK_LIBRARY_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
LOOKBOOK_ROOT="${LOOKBOOK_ROOT:-$(cd -- "$LOOKBOOK_LIBRARY_DIR/../.." && pwd)}"
LOOKBOOK_PORT="${LOOKBOOK_PORT:-4000}"
LOOKBOOK_HEALTH_URL="http://127.0.0.1:$LOOKBOOK_PORT/healthz/primer-view-components"
LOOKBOOK_HEALTH_BODY="primer-view-components"
LOOKBOOK_CSS_READY_FILE="$LOOKBOOK_ROOT/demo/tmp/pids/css-ready"

lookbook_rails_ready() {
  local response
  response=$(curl --silent --max-time 2 --write-out '\n%{http_code}' "$LOOKBOOK_HEALTH_URL") || return 1
  [ "$response" = "$LOOKBOOK_HEALTH_BODY"$'\n200' ]
}

lookbook_assets_ready() {
  curl --fail --silent --output /dev/null --max-time 2 http://127.0.0.1:3036/vite-dev/@vite/client &&
    [ -s "$LOOKBOOK_ROOT/demo/app/assets/builds/application.css" ] &&
    [ -f "$LOOKBOOK_CSS_READY_FILE" ]
}

lookbook_ready() {
  lookbook_rails_ready && lookbook_assets_ready
}

lookbook_wait_for_assets() {
  local deadline=$((SECONDS + ${1:-300}))
  until lookbook_assets_ready; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "Timed out waiting for Lookbook assets." >&2
      return 1
    fi
    sleep 0.2
  done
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
    if [ "${2:-}" != "1" ] && lookbook_ready; then
      return 99
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "Timed out waiting for the Lookbook startup lock." >&2
      return 1
    fi
    sleep 0.2
  done
}

lookbook_wait_for_server() {
  local pid=$1
  local deadline=$((SECONDS + ${2:-300}))
  while ! lookbook_ready; do
    if ! kill -0 "$pid" 2>/dev/null; then
      local status=0
      wait "$pid" || status=$?
      echo "Lookbook exited before it became ready." >&2
      if [ "$status" -eq 0 ]; then
        status=1
      fi
      return "$status"
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "Timed out waiting for Lookbook to become ready." >&2
      return 1
    fi
    sleep 0.2
  done
}
