#!/bin/bash
set -eu
tmp=$(mktemp -d)
HOME="$tmp" OLLAMA_MODELS="$HOME/models" OLLAMA_HOST=127.0.0.1:19047 OLLAMA_NO_CLOUD=1 ollama serve >"$tmp/server.log" 2>&1 &
server=$!
python3 -c 'import http.server as h
class Handler(h.BaseHTTPRequestHandler):
 def do_GET(self):
  if self.path in ("/known","/unknown","/exact"):
   self.send_response(200)
   if self.path=="/known": self.send_header("Content-Length","5")
   self.end_headers()
   self.wfile.write(b"1234" if self.path=="/exact" else b"12345")
   return
  self.send_response(302 if self.path=="/" else 200)
  self.send_header("Location","/destination")
  self.end_headers()
h.HTTPServer(("127.0.0.1",19048),Handler).serve_forever()' &
fixture=$!
trap 'kill "$server" "$fixture" 2>/dev/null || true; rm -rf "$tmp"' EXIT
sleep 2
kill -0 "$server" "$fixture"
QB_LIVE_OLLAMA=http://127.0.0.1:19047 QB_REDIRECT=http://127.0.0.1:19048 swift test
