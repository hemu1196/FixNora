#!/bin/zsh
set -eu
cd "$(dirname "$0")"
FIXNORA_ROOT="$PWD"
mkdir -p "$FIXNORA_ROOT/.runtime"
PY="$FIXNORA_ROOT/.venv/bin/python"
if [[ ! -x "$PY" ]]; then
  command -v python3 >/dev/null || { echo 'Python 3.13 is required.'; exit 1; }
  python3 -m venv "$FIXNORA_ROOT/.venv"
  "$FIXNORA_ROOT/.venv/bin/pip" install -r "$FIXNORA_ROOT/backend/requirements.txt"
fi
"$PY" -c 'import fastapi, uvicorn, sqlalchemy, reportlab, PIL, multipart' || { echo 'Dependencies missing. Run .venv/bin/pip install -r backend/requirements.txt'; exit 1; }
if [[ ! -f "$FIXNORA_ROOT/repair_app/build/web/index.html" ]]; then
  command -v flutter >/dev/null || { echo 'Flutter is required to build the website.'; exit 1; }
  (cd "$FIXNORA_ROOT/repair_app" && flutter pub get && flutter build web --release)
fi
if curl -fsS http://127.0.0.1:8000/health | "$PY" -c 'import json,sys; assert json.load(sys.stdin).get("version")=="2.0.0"' 2>/dev/null; then
  echo 'FixNora backend is already running.'
else
  if lsof -tiTCP:8000 -sTCP:LISTEN >/dev/null; then echo 'Port 8000 is occupied by another service. Stop it first.'; exit 1; fi
  (cd "$FIXNORA_ROOT/backend" && nohup "$PY" -m uvicorn app.main:app --host 0.0.0.0 --port 8000 > "$FIXNORA_ROOT/.runtime/backend.log" 2>&1 & echo $! > "$FIXNORA_ROOT/.runtime/backend.pid")
fi
for attempt in {1..30}; do
  if curl -fsS http://127.0.0.1:8000/health >/dev/null 2>&1; then break; fi
  sleep 1
done
curl -fsS http://127.0.0.1:8000/health >/dev/null || { cat "$FIXNORA_ROOT/.runtime/backend.log"; exit 1; }
if curl -fsS http://127.0.0.1:8080/ | grep -q 'FixNora'; then
  echo 'FixNora website is already running.'
else
  if lsof -tiTCP:8080 -sTCP:LISTEN >/dev/null; then echo 'Port 8080 is occupied by another service. Stop it first.'; exit 1; fi
  (cd "$FIXNORA_ROOT/repair_app/build/web" && nohup "$PY" -m http.server 8080 --bind 0.0.0.0 > "$FIXNORA_ROOT/.runtime/web.log" 2>&1 & echo $! > "$FIXNORA_ROOT/.runtime/web.pid")
fi
FIXNORA_IP=$(ifconfig en0 | awk '/inet / {print $2; exit}')
echo "Website: http://127.0.0.1:8080"
echo "Backend: http://127.0.0.1:8000"
echo "Android backend: http://${FIXNORA_IP:-YOUR_MAC_IP}:8000"
echo 'Keep Mac and Android on the same Wi-Fi. Use stop.command to stop FixNora.'
echo 'Database and uploads are preserved. Demo initialization never deletes user-created data.'
open http://127.0.0.1:8080
