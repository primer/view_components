#!/bin/bash

until curl --fail --silent --output /dev/null --max-time 2 http://localhost:4000/healthz; do
  sleep 1
done

exec sleep infinity
