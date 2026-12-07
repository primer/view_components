#!/bin/bash

# Prevent concurrent editor attachments from starting separate dev servers.
lockfile=$(git rev-parse --git-path lookbook-start.lock)
exec 9>"$lockfile"
if ! flock -n 9; then
  echo "Lookbook startup is already running."
  exit 0
fi

# Reattaching to a codespace runs this again. Leave a running server alone.
if curl --fail --silent --output /dev/null --max-time 2 http://localhost:4000/healthz; then
  echo "Lookbook is already running at http://localhost:4000/lookbook/"
  exit 0
fi

exec script/dev
