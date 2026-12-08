#!/bin/bash

set -e

"$(dirname -- "${BASH_SOURCE[0]}")/post-attach-command.sh"
echo "LOOKBOOK_PLAYWRIGHT_READY"
exec tail -f /dev/null
