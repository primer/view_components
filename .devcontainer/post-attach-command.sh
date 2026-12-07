#!/bin/bash

# Reattaching to a codespace runs this again. Leave a running server alone.
if curl --fail --silent --output /dev/null --max-time 2 http://localhost:4000/healthz; then
  echo "Lookbook is already running at http://localhost:4000/lookbook/"
  exit 0
fi

exec script/dev
