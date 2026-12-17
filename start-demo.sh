#!/bin/bash
set -eu
cd "$(dirname "$0")"
export PATH="$HOME/Library/Android/sdk/platform-tools:$PATH"
adb reverse tcp:8000 tcp:8003
if curl -fsS http://127.0.0.1:8003/health 2>/dev/null | grep -q 'aftercall'; then
 echo 'AfterCall is already online. USB forwarding refreshed.'
 exit 0
fi
PORT=8003 exec sh server/start.sh
