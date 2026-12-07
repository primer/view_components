#!/bin/bash

lockfile=$(git rev-parse --git-path lookbook-start.lock)
exec 9>"$lockfile"

if flock -n 9; then
  if curl --fail --silent --output /dev/null --max-time 2 http://localhost:4000/healthz; then
    exec sleep infinity
  fi

  exec script/dev
fi

until curl --fail --silent --output /dev/null --max-time 2 http://localhost:4000/healthz; do
  sleep 1
done

exec sleep infinity
