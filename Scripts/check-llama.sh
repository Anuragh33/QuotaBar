#!/bin/bash
set -euo pipefail
model="${1:?Supply the path to a small local GGUF model}"
[[ "$model" = /* ]] || model="$PWD/$model"
cd "$(dirname "$0")/.."
port=$(python3 -c 'import socket
with socket.socket() as s:
 s.bind(("127.0.0.1",0))
 print(s.getsockname()[1])')
url="http://127.0.0.1:$port"
tmp=$(mktemp -d)
env -i PATH="$PATH" HOME="$tmp" llama-server -m "$model" --metrics --host 127.0.0.1 --port "$port" -ngl 0 -c 512 -np 1 >"$tmp/server.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; rm -rf "$tmp"' EXIT
for i in {1..60}; do
  if ! kill -0 "$pid" 2>/dev/null; then tail -8 "$tmp/server.log"; exit 1; fi
  if curl --noproxy '*' -fs "$url/health" >/dev/null; then break; fi
  sleep 0.5
done
kill -0 "$pid"
curl --noproxy '*' -fsS --max-time 30 "$url/completion" -H 'Content-Type: application/json' -d '{"prompt":"Once upon a time","n_predict":8,"temperature":0}' >/dev/null
QB_LLAMA_RECHECK=1 QB_LLAMA="$url" swift test --filter ServerTests.liveLlama
