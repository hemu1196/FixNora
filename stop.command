#!/bin/zsh
set -eu
cd "$(dirname "$0")"
for name in backend web; do
  file=".runtime/$name.pid"
  if [[ -f "$file" ]]; then
    pid=$(cat "$file")
    args=$(ps -p "$pid" -o command= 2>/dev/null || true)
    if [[ "$args" == *"uvicorn app.main:app"* || "$args" == *"http.server 8080"* ]]; then kill "$pid" 2>/dev/null || true; fi
    rm -f "$file"
  fi
done
echo 'Stopped owned FixNora processes. Your data is preserved.'
