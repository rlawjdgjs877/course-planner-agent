#!/usr/bin/env bash
# Plann 한 번에 실행 (Mac·Linux). "Plann 실행 (Mac).command" 를 더블클릭하면 이 스크립트가 돈다.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BACKEND="$ROOT/backend"; FRONTEND="$ROOT/frontend"; MARKS="$ROOT/.launcher"
mkdir -p "$MARKS"
say() { printf '\n== %s\n' "$1"; }
fail() { printf '\n!! %s\n' "$1"; read -r -p "엔터를 누르면 끝납니다 " _; exit 1; }
hash_of() { if command -v shasum >/dev/null; then cat "$@" | shasum -a 256 | cut -d' ' -f1; else cat "$@" | sha256sum | cut -d' ' -f1; fi; }

echo "Plann 실행기 (처음엔 설치 때문에 5~10분 걸릴 수 있어요)"

PY=""
for cmd in python3 python; do
  if command -v "$cmd" >/dev/null && "$cmd" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)' 2>/dev/null; then PY="$cmd"; break; fi
done
node_ok() { command -v node >/dev/null && [ "$(node -v | sed 's/^v//; s/\..*//')" -ge 20 ]; }
if [ -z "$PY" ] || ! node_ok; then
  if command -v brew >/dev/null; then
    say "Python·Node.js 설치 중 (Homebrew)"
    [ -z "$PY" ] && brew install python@3.12 && PY=python3
    node_ok || brew install node
  fi
fi
[ -n "$PY" ] || fail "Python 3.10 이상이 필요합니다. https://www.python.org 에서 설치한 뒤 다시 실행해 주세요."
node_ok || fail "Node.js 20 이상이 필요합니다. https://nodejs.org 에서 LTS 를 설치한 뒤 다시 실행해 주세요."

busy() { (command -v lsof >/dev/null && lsof -iTCP:"$1" -sTCP:LISTEN >/dev/null 2>&1); }
if busy 8000 || busy 3000; then fail "8000번이나 3000번 포트가 이미 쓰이고 있어요. Plann 이 켜져 있다면 http://localhost:3000 으로 들어가세요."; fi

VENV_PY="$BACKEND/.venv/bin/python"
[ -x "$VENV_PY" ] || { say "백엔드 가상환경 만드는 중"; "$PY" -m venv "$BACKEND/.venv"; }
REQ_HASH="$(hash_of "$BACKEND/requirements.txt" "$BACKEND/requirements-import.txt")"
if [ "$(cat "$MARKS/backend.hash" 2>/dev/null)" != "$REQ_HASH" ]; then
  say "백엔드 패키지 설치 중"
  "$VENV_PY" -m pip install -q --upgrade pip
  "$VENV_PY" -m pip install -q -r "$BACKEND/requirements-import.txt" || fail "백엔드 패키지를 설치하지 못했습니다."
  if [ ! -d "/Applications/Google Chrome.app" ] && ! command -v google-chrome >/dev/null; then
    say "크롬이 없어 학교 로그인용 브라우저 받는 중"; "$VENV_PY" -m playwright install chromium || true
  fi
  echo "$REQ_HASH" > "$MARKS/backend.hash"
fi
[ -f "$BACKEND/.env" ] || cp "$BACKEND/.env.example" "$BACKEND/.env"

LOCK_HASH="$(hash_of "$FRONTEND/package-lock.json")"
if [ ! -d "$FRONTEND/node_modules" ] || [ "$(cat "$MARKS/frontend.hash" 2>/dev/null)" != "$LOCK_HASH" ]; then
  say "프론트엔드 패키지 설치 중"
  (cd "$FRONTEND" && npm ci --no-audit --no-fund) || fail "프론트엔드 패키지를 설치하지 못했습니다."
  echo "$LOCK_HASH" > "$MARKS/frontend.hash"
fi

say "서버 켜는 중 (이 창을 닫거나 Ctrl+C 를 누르면 꺼집니다)"
(cd "$BACKEND" && exec "$VENV_PY" -m uvicorn app.main:app --port 8000) &
BACK=$!
(cd "$FRONTEND" && exec npm run dev) &
FRONT=$!
trap 'kill $BACK $FRONT 2>/dev/null' EXIT INT TERM

URL="http://localhost:3000"
for _ in $(seq 1 120); do
  sleep 2
  if curl -fsS -o /dev/null "$URL" 2>/dev/null; then
    printf '\nPlann 이 열렸어요: %s  (샘플 학생: %s/?demo=1)\n' "$URL" "$URL"
    if command -v open >/dev/null; then open "$URL"; elif command -v xdg-open >/dev/null; then xdg-open "$URL" >/dev/null 2>&1 || true; fi
    wait
    exit 0
  fi
done
fail "4분이 지나도 사이트가 뜨지 않았습니다. 위에 나온 오류를 확인해 주세요."
