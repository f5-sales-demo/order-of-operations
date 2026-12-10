#!/usr/bin/env bash
set -euo pipefail

domain=order-of-operations.f5-sales-demo.com
baseline=$domain
explicit=policy-lb.$domain
inherited=policy-namespace.$domain
probe_header=X-Order-Of-Operations-Probe
trace_header=X-Order-Of-Operations-Id

request() {
  local host=$1 path=$2 expected=$3 marker=${4:-health}
  local trace response body code
  trace=$(python3 -c 'from uuid import uuid4; print(uuid4().hex)')
  response=$(curl --disable --proto '=https' --connect-timeout 5 --max-time 12 \
    --max-filesize 65536 --silent --show-error --write-out '\n%{http_code}' \
    --user-agent "ooo-service-policy/$trace" \
    --header "$probe_header: $marker" --header "$trace_header: $trace" \
    "https://$host$path?ooo_trace=$trace")
  code=${response##*$'\n'}
  body=${response%$'\n'*}
  if [[ "$code" != "$expected" ]]; then
    printf '%s %s %s expected HTTP %s, received %s (trace %s)\n' \
      "$host" "$path" "$marker" "$expected" "$code" "$trace" >&2
    return 1
  fi
  if [[ "$code" == 200 ]]; then
    python3 -c '
import json
import sys

path, probe_header, marker, trace_header, trace = sys.argv[1:]
response = json.load(sys.stdin)
if path == "/health":
    if response.get("status") != "healthy" or response.get("component") != "origin-server":
        raise SystemExit("/health did not report a healthy origin")
else:
    headers = {name.casefold(): value for name, value in response["headers"].items()}
    if headers.get(probe_header.casefold()) != marker or headers.get(trace_header.casefold()) != trace:
        raise SystemExit("/httpbin/get did not echo the current probe and correlation headers")
' "$path" "$probe_header" "$marker" "$trace_header" "$trace" <<<"$body"
  fi
  printf '%s %s %s HTTP %s (trace %s)\n' "$host" "$path" "$marker" "$code" "$trace"
}

compare() {
  local marker=$1 explicit_code=$2 namespace_code=$3
  request "$baseline" /httpbin/get 200 "$marker"
  request "$explicit" /httpbin/get "$explicit_code" "$marker"
  request "$inherited" /httpbin/get "$namespace_code" "$marker"
}

case ${1:-matrix} in
order)
  compare order 200 403
  exit 0
  ;;
matrix) ;;
*)
  printf 'Usage: %s [order|matrix]\n' "$0" >&2
  exit 2
  ;;
esac

request "$baseline" /health 200
request "$explicit" /health 200
request "$inherited" /health 200
for _ in 1 2 3; do
  compare order 200 403
  compare lb-only 200 403
  compare namespace-only 403 200
  compare shared-only 200 200
  compare no-match 403 403
done
