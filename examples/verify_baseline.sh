#!/usr/bin/env bash
set -euo pipefail

base_url=https://order-of-operations.f5-sales-demo.com
trace_header=X-Order-Of-Operations-Id

get() {
  local path=$1 response code
  shift
  response=$(curl --disable --proto '=https' --connect-timeout 5 --max-time 12 \
    --max-filesize 65536 --fail --silent --show-error --write-out '\n%{http_code}' \
    "$@" "$base_url$path")
  code=${response##*$'\n'}
  if [[ "$code" != 200 ]]; then
    printf '%s expected verified HTTPS 200, received %s\n' "$path" "$code" >&2
    return 1
  fi
  printf '%s\n' "${response%$'\n'*}"
}

get /health | python3 -c '
import json
import sys

response = json.load(sys.stdin)
if response.get("status") != "healthy" or response.get("component") != "origin-server":
    raise SystemExit("/health did not report a healthy origin")
'
printf '%s\n' '/health HTTP 200, origin reports healthy'

trace=$(python3 -c 'from uuid import uuid4; print(uuid4().hex)')
get /httpbin/get --header "$trace_header: $trace" |
  python3 -c '
import json
import sys

name, trace = sys.argv[1:]
headers = {key.casefold(): value for key, value in json.load(sys.stdin)["headers"].items()}
if headers.get(name.casefold()) != trace:
    raise SystemExit("/httpbin/get did not echo the current correlation header")
' "$trace_header" "$trace"
printf '%s\n' '/httpbin/get HTTP 200, current correlation header echoed'

if ! get /whoami/ | awk '/^Hostname: [^[:space:]]/ {found=1} END {exit !found}'; then
  printf '%s\n' '/whoami/ did not return an origin hostname' >&2
  exit 1
fi
printf '%s\n' '/whoami/ HTTP 200, origin hostname present'
