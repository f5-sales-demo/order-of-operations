#!/usr/bin/env bash
set -euo pipefail

domain='order-of-operations.f5-sales-demo.com'
selector=policy-selectors.$domain
control=policy-selector-control.$domain
tcp=policy-tcp-sni.$domain
tcp_control=policy-tcp-sni-control.$domain
tcp_namespace=policy-tcp-ns.$domain
tcp_namespace_control=policy-tcp-ns-control.$domain
tcp_bypass=policy-tcp-bypass.$domain
header_order=policy-header-order.$domain
header_control=policy-header-control.$domain

request() {
  local host=$1 path=$2 marker=$3 expected=$4 origin_marker=${5:-}
  local -a request_headers=(--header "X-Order-Of-Operations-Probe: $marker")
  local trace response body details code verify tls_time curl_status=0
  trace=$(python3 -c 'from uuid import uuid4; print(uuid4().hex)')
  if [[ -n $origin_marker ]]; then
    request_headers+=(--header 'X-Order-Of-Operations-Case: origin-header-order')
  fi
  if [[ $origin_marker == supplied ]]; then
    request_headers+=(--header 'X-Order-Of-Operations-Origin-Marker: ooo-edge-insertion')
  fi
  response=$(curl --disable --proto '=https' --http1.1 --connect-timeout 5 --max-time 12 \
    --max-filesize 65536 --silent --show-error \
    --write-out '\n%{http_code} %{ssl_verify_result} %{time_appconnect}' \
    --user-agent "ooo-service-policy/$trace" \
    --header "X-Order-Of-Operations-Id: $trace" \
    "${request_headers[@]}" "https://$host$path?ooo_trace=$trace" 2>/dev/null) || curl_status=$?
  body=${response%$'\n'*}
  details=${response##*$'\n'}
  read -r code verify tls_time <<<"$details"

  if [[ $expected == closed ]]; then
    if [[ $code == 000 && $verify == 0 && $tls_time =~ [1-9] && $curl_status =~ ^(52|56)$ ]]; then
      printf '%s %s closed after TLS without an HTTP response (cURL %s, TLS time %s, trace %s)\n' \
        "$host" "$marker" "$curl_status" "$tls_time" "$trace"
      return
    fi
  elif [[ $curl_status == 0 && $verify == 0 && $code == "$expected" ]]; then
    if [[ $code == 200 ]]; then
      python3 -c '
import json
import sys

path, marker, trace, origin_marker = sys.argv[1:]
response = json.load(sys.stdin)
if path == "/health":
    if response.get("status") != "healthy" or response.get("component") != "origin-server":
        raise SystemExit("Expected a healthy origin")
else:
    headers = {name.casefold(): value for name, value in response["headers"].items()}
    if headers.get("x-order-of-operations-probe") != marker or headers.get("x-order-of-operations-id") != trace:
        raise SystemExit("Origin did not echo the current marker and trace")
    if origin_marker:
        actual = headers.get("x-order-of-operations-origin-marker")
        expected = None if origin_marker == "absent" else "ooo-edge-insertion"
        if actual != expected:
            raise SystemExit(f"Origin marker did not match the {origin_marker} arm")
' "$path" "$marker" "$trace" "$origin_marker" <<<"$body"
    fi
    printf '%s %s HTTP %s (trace %s)\n' "$host" "${origin_marker:-$marker}" "$code" "$trace"
    return
  fi

  printf '%s %s expected %s, got HTTP %s (cURL %s, TLS verify %s, trace %s)\n' \
    "$host" "$marker" "$expected" "$code" "$curl_status" "$verify" "$trace" >&2
  return 1
}

shared_label_matrix() {
  local selection order label host shared local_selector shared_action local_action shared_decision local_decision decision expected marker
  for selection in lb ns; do
    for order in allow deny; do
      for label in match miss omitted; do
        host="combo-$selection-$order-$label.$domain"
        request "$host" /health health 200
        for shared in any match miss; do
          for local_selector in any match miss; do
            for shared_action in allow deny; do
              for local_action in allow deny; do
                marker="shared-label-$shared-$shared_action-$local_selector-$local_action"
                shared_decision=
                local_decision=
                if [[ $shared == any || $shared == "$label" ]]; then
                  shared_decision=$shared_action
                fi
                if [[ $local_selector == any || $local_selector == "$label" ]]; then
                  local_decision=$local_action
                fi
                if [[ $order == allow ]]; then
                  decision=${local_decision:-$shared_decision}
                else
                  decision=${shared_decision:-$local_decision}
                fi
                expected=403
                if [[ $decision == allow ]]; then
                  expected=200
                fi
                request "$host" /httpbin/get "$marker" "$expected"
              done
            done
          done
        done
        request "$host" /httpbin/get "shared-label-$order-next" 200
        request "$host" /httpbin/get "shared-label-$order-terminal" 403
        request "$host" /httpbin/get "shared-label-$order-log" 200
      done
    done
  done
}

case ${1:-https} in
https)
  for _ in 1 2 3; do
    for host in "$selector" "$control"; do
      request "$host" /health health 200
      request "$host" /httpbin/get shared-only 200
      request "$host" /httpbin/get combine 200
      request "$host" /httpbin/get no-match 403
    done
    for marker in exact-name exact-group regex-group server-label; do
      request "$selector" /httpbin/get "$marker" 200
      request "$control" /httpbin/get "$marker" 403
    done
  done
  ;;
combinations)
  for selection in lb ns; do
    for endpoint in allow-match allow-miss deny-match deny-miss; do
      request "combo-$selection-$endpoint.$domain" /health health 200
    done
    for _ in 1 2 3; do
      request "combo-$selection-allow-match.$domain" /httpbin/get label-order-conflict 200
      request "combo-$selection-allow-miss.$domain" /httpbin/get label-order-conflict 403
      request "combo-$selection-deny-match.$domain" /httpbin/get label-order-conflict 403
      request "combo-$selection-deny-miss.$domain" /httpbin/get label-order-conflict 403
    done
  done
  ;;
shared-labels)
  shared_label_matrix
  ;;
header-order)
  for _ in 1 2 3; do
    request "$header_order" /health health 200
    request "$header_control" /health health 200
    request "$header_order" /httpbin/get header-order 200 inserted
    request "$header_control" /httpbin/get header-order 200 absent
    request "$header_control" /httpbin/get header-order 200 supplied
  done
  ;;
tcp-hierarchy)
  for _ in 1 2 3; do
    request "$tcp_bypass" /httpbin/get tcp-sni 200
    request "$tcp" /httpbin/get tcp-sni 200
    request "$tcp_control" /httpbin/get tcp-sni closed
    request "$tcp_namespace" /httpbin/get tcp-sni 200
    request "$tcp_namespace_control" /httpbin/get tcp-sni closed
  done
  ;;
tcp-control)
  for _ in 1 2 3; do
    for host in "$tcp" "$tcp_control"; do
      request "$host" /health health 200
      request "$host" /httpbin/get tcp-control 200
    done
  done
  ;;
tcp-policy)
  for _ in 1 2 3; do
    request "$tcp" /httpbin/get tcp-sni 200
    request "$tcp_control" /httpbin/get tcp-sni closed
  done
  ;;
*)
  printf 'Usage: %s [https|combinations|shared-labels|header-order|tcp-control|tcp-policy|tcp-hierarchy]\n' "$0" >&2
  exit 2
  ;;
esac
