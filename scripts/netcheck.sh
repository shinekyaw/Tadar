#!/usr/bin/env bash
# Run while ONLY Tadar is connected. Writes netcheck.log in the project folder.
LOG="$(cd "$(dirname "$0")/.." && pwd)/netcheck.log"
check() { # label, curl args...
  local label="$1"; shift
  local out; out=$(curl -s -m 12 -o /dev/null -w '%{http_code} %{time_total}s' "$@" 2>&1)
  echo "$label: $out (curl exit $?)"
}
{
  date
  echo "--- VPNs connected"; scutil --nc list | grep '(Connected)' || echo none
  echo "--- proxy macOS is using"; scutil --proxy
  echo "--- helper ports"; lsof -nP -a -c outline-b -iTCP -sTCP:LISTEN | awk 'NR>1{print $9}'
  echo "--- route to the VPN server, and can it be reached"
  SERVER=$(sed -nE 's/.*"host" : "([^"]+)".*/\1/p' "$HOME/Library/Application Support/OutlineCraft/state.json" | head -1)
  route -n get "$SERVER" | grep -E 'interface|gateway'
  nc -z -G 8 "$SERVER" 80 2>&1
  echo "--- address seen through Tadar"
  curl -sS -m 12 -x http://127.0.0.1:17890 https://api.anthropic.com/cdn-cgi/trace 2>&1 | grep -E '^(ip|loc)=|curl'
  echo "--- through Tadar"
  for u in https://www.google.com https://www.facebook.com https://api.anthropic.com; do
    check "$u" -x http://127.0.0.1:17890 "$u"
  done
  echo "--- direct, no proxy"
  for u in https://www.google.com https://www.facebook.com https://example.com; do
    check "$u" --noproxy '*' "$u"
  done
} 2>&1 | tee "$LOG"
