# Order of Operations maintenance

The Pages workflow publishes from `docs/` when documentation changes reach `main`. The reference
source is `docs/en/service-policies.mdx`, and `docs/llms-config.json` controls which pages the text
exports promote. Keep the public reference and the inventory below aligned with verified policy
behavior when the live configuration changes.

## Live resources

The resources are in the `f5-sales-demo` tenant. Their public hostnames use
`order-of-operations.f5-sales-demo.com`. The baseline uses that exact name. Other hostnames prefix
it with the listener or SNI name shown below. The listeners use the public default VIP and managed
DNS in the existing `system/f5-sales-demo.com` zone. HTTP load balancers use HTTPS with AutoCert.
TCP load balancers use TLS-over-TCP with AutoCert and SNI on port 443.

| Namespace | Origin pool | Health check |
| --- | --- | --- |
| `order-of-operations` | `baseline-origin` | `baseline-health` |
| `ooo-policy-lab` | `policy-lab-origin` | `policy-lab-health` |
| `ooo-policy-tcp` | `tcp-trace-origin` | `tcp-trace-health` |
| `ooo-combo-allow-first` | `combo-origin` | `combo-health` |
| `ooo-combo-deny-first` | `combo-origin` | `combo-health` |

Each pool uses the shared origin at `20.122.131.42:80` with origin TLS disabled. Each listener uses
its namespace's pool. The baseline health check uses HTTP `/health` and the origin server name.
Its interval is 15 seconds, timeout is 3 seconds, and healthy and unhealthy thresholds are 3 and 1.

| Namespace | Listener | Selected policies in order |
| --- | --- | --- |
| `order-of-operations` | `baseline-lb` | Bypass |
| `order-of-operations` | `policy-lb` | Explicit. `ooo-sp-lb-local`, then `shared/ooo-sp-shared-demo`. |
| `order-of-operations` | `policy-namespace` | Namespace. `shared/ooo-sp-shared-demo`, then `ooo-sp-namespace-local`. |
| `ooo-policy-lab` | `policy-selectors` and `policy-selector-control` | Explicit. `ooo-selector-health`, `shared/ooo-sp-shared-demo`, `ooo-exact-name`, `ooo-exact-group`, `ooo-regex-group`, `ooo-server-label`, then `ooo-combining`. |
| `ooo-policy-lab` | `policy-header-order` and `policy-header-control` | Explicit. Both select `ooo-origin-header-order`. |
| `ooo-policy-lab` | `policy-tcp-sni` | Explicit. `ooo-tcp-allow`, then `ooo-tcp-deny`. The SNI names are `policy-tcp-sni` and `policy-tcp-sni-control`. |
| `ooo-policy-tcp` | `policy-tcp-ns` | Namespace. `ooo-tcp-ns-allow`, then `ooo-tcp-ns-deny`. The SNI names are `policy-tcp-ns` and `policy-tcp-ns-control`. |
| `ooo-policy-tcp` | `policy-tcp-bypass` | Bypass. The namespace deny also names its SNI. |

The HTTPS selector listeners carry `ves.io/app_type=ooo-selector-primary` and
`ves.io/app_type=ooo-selector-control`, respectively. Only `policy-header-order` has
`more_option.request_headers_to_add` for `x-order-of-operations-origin-marker`, set to
`ooo-edge-insertion` with append disabled.

### Shared and local server selectors

Each row lists the listener names before the common domain suffix. The same ordered list is
configured on the three explicit listeners and inherited from the namespace by the other three.

| Namespace | Explicit listeners | Namespace listeners |
| --- | --- | --- |
| `ooo-combo-allow-first` | `combo-lb-allow-match`, `combo-lb-allow-miss`, `combo-lb-allow-omitted` | `combo-ns-allow-match`, `combo-ns-allow-miss`, `combo-ns-allow-omitted` |
| `ooo-combo-deny-first` | `combo-lb-deny-match`, `combo-lb-deny-miss`, `combo-lb-deny-omitted` | `combo-ns-deny-match`, `combo-ns-deny-miss`, `combo-ns-deny-omitted` |

| Listener suffix | Configured `ves.io/app_type` | Generated virtual host `ves.io/app_type` |
| --- | --- | --- |
| `-match` | `ooo-combined-match` | `ooo-combined-match` |
| `-miss` | `ooo-combined-miss` | `ooo-combined-miss` |
| `-omitted` | Key absent | Key absent |

The generated virtual host is `ves-io-http-loadbalancer-<listener>`. Both views also carry
`order-of-operations=service-policy-combinations` on the original eight and
`order-of-operations=shared-server-selectors-38` on the four omitted-label listeners.

| Order | Ordered references |
| --- | --- |
| Local first | `ooo-combined-label-allow`, `shared/ooo-combined-shared-deny`, `ooo-local-label-any`, `ooo-local-label-match`, `ooo-local-label-miss`, `shared/ooo-shared-label-any`, `shared/ooo-shared-label-match`, `shared/ooo-shared-label-miss` |
| Shared first | `shared/ooo-combined-shared-deny`, `ooo-combined-label-allow`, `shared/ooo-shared-label-any`, `shared/ooo-shared-label-match`, `shared/ooo-shared-label-miss`, `ooo-local-label-any`, `ooo-local-label-match`, `ooo-local-label-miss` |

Unqualified references belong to the listener's namespace. The new policies use `FIRST_MATCH` and the
same selectors in each scope.

| Policy suffix | Server selection |
| --- | --- |
| `-any` | `any_server: {}` |
| `-match` | `spec.server_selector.expressions: ["ves.io/app_type=ooo-combined-match"]` |
| `-miss` | `spec.server_selector.expressions: ["ves.io/app_type=ooo-combined-miss"]` |

Explicit mode uses `ves-io-http-loadbalancer-network-security-<listener>`. Inherited mode uses
`ves-io-active-service-policies-network-security-<namespace>`. The sets live in the listener's
namespace and default to `DENY`. The original local allow targets the matching app type. The
original shared deny uses `any_server` and also allows the health path.

## Manual verification

From a checkout, run the probes with Bash, Python 3, and cURL. The targeted `order` check returns
HTTP 200 on baseline and explicit, and HTTP 403 on namespace. The full checks also cover health,
origin echoes, default deny, server selectors, header insertion, and TCP connection outcomes.

```bash
bash examples/verify_baseline.sh
bash examples/verify_service_policies.sh order
bash examples/verify_service_policies.sh
bash examples/verify_policy_selectors.sh
bash examples/verify_policy_selectors.sh combinations
bash examples/verify_policy_selectors.sh shared-labels
bash examples/verify_policy_selectors.sh header-order
bash examples/verify_policy_selectors.sh tcp-hierarchy
```

For a DNS problem, compare the two authoritative answers and the recursive answer.

```bash
dig @ns1.f5clouddns.com order-of-operations.f5-sales-demo.com A
dig @ns2.f5clouddns.com order-of-operations.f5-sales-demo.com A
dig order-of-operations.f5-sales-demo.com A
```

For TLS, check AutoCert state and the validation reason on the load balancer. For an origin failure,
check the default pool reference and the health check. For a policy difference, read the listener's
mode, the namespace's `active_service_policies`, and the ordered references in the generated set.
Correlate HTTP requests by virtual host, method, path, time window, and the probe's
`ooo-service-policy/<trace>` User-Agent. Compare `rsp_code_details` and `policy_hits` with the HTTP
status and correlation header echoed by the origin. Correlate TCP connections by SNI and time window.

## Verification records

### Isolated HTTP reference and label controls

The isolated fixture exercised 78 cases across explicit and namespace modes, three app-type states,
and actual shared-only, local-only, and neither-reference lists. When neither test policy was
referenced, a neutral policy with an unrelated marker held the selected list open for the
default-deny check. Matching allow rules returned HTTP 200 with the current origin echo, matching
deny rules returned HTTP 403, and unmatched lists reported `default_deny`. The edge identified the
expected policy set and rule in each terminal case.

With the matching shared policy active in the namespace, the same request returned HTTP 403 when
its explicit reference was replaced with the neutral policy and HTTP 200 when the shared reference
was restored. The shared allow also returned HTTP 200 with matching, different, and absent
`demo-owner`, `demo-staging`, and `demo-use-case` labels on the listener.

The custom key `ooo-optional-server-role` appeared on the generated virtual host as `selected` or
`other` when configured and remained absent when omitted. The exact expression
`ooo-optional-server-role=selected` allowed only the `selected` case. The other two reached default
deny. Bypass returned HTTP 200 with an origin echo and no policy hit across all three app-type
states, including when the active namespace list contained the matching local deny.

### HTTP listener modes

The three mode fields below are under the HTTP load balancer's `spec`. The isolated namespace list
contained a matching deny for the mode probes. The explicit control used a different matching deny
so the edge record could identify the selected list.

| Fields submitted | Save | Normalized readback | Marked request |
| --- | --- | --- | --- |
| None | HTTP 200 | Namespace | HTTP 403 from the namespace rule |
| `active_service_policies` | HTTP 200 | Explicit | HTTP 403 from the explicit rule |
| `service_policies_from_namespace` | HTTP 200 | Namespace | HTTP 403 from the namespace rule |
| `no_service_policies` | HTTP 200 | Bypass | HTTP 200 with origin echo |
| `active_service_policies` and `service_policies_from_namespace` | HTTP 400 | Prior bypass | HTTP 200 with origin echo |
| `active_service_policies` and `no_service_policies` | HTTP 400 | Prior bypass | HTTP 200 with origin echo |
| `service_policies_from_namespace` and `no_service_policies` | HTTP 400 | Prior bypass | HTTP 200 with origin echo |
| All three | HTTP 400 | Prior bypass | HTTP 200 with origin echo |

Submitting an empty explicit `policies` list returned HTTP 400 and preserved bypass. An empty
namespace list was accepted and the namespace mode stayed selected. XC listed the built-in
`shared/ves-io-always-allow` entry and the namespace-specific set returned HTTP 404. The request
reached the origin with an empty policy-hit list. The isolated listener, generated virtual host,
namespace, policies, and managed DNS entry were removed and their absence verified.

### Shared selector matrix and continuation

The `shared-labels` probe sends every pair of shared/local selectors and terminal actions to all
12 listeners. During live qualification, the 432 cases matched the expected 168 allows and 264
denies, with 96 of the denies attributed to the generated set's default. Both policies were eligible
with the same action in 72 cases. The terminal rule's policy name and namespace proved which
reference ran first. Rule names follow `<scope>-<selector>-<action>` for the matrix cases.

The 36 continuation requests covered all 12 listeners. The `next` marker matched `NEXT_POLICY`.
The later deny in the same policy was skipped, and the next matching policy's `next-allow` decided.
The `terminal` marker stopped at `terminal-deny`. The `log` marker recorded `log-only-deny`
in `policy_rules_matched_for_logging` and matched `log-allow` in the same policy. All 12 health checks returned HTTP 200.

The [sanitized per-case evidence](evidence/shared-server-selectors.csv) contains the checked
configuration, expected terminal rule, edge attribution, TLS result, and origin-echo result.
Health responses were checked by the probe separately. The `trace` field is the probe's synthetic
identifier. Query access logs using the generated virtual-host name, method `GET`, request path
`/httpbin/get`, and the run's time window. Match the User-Agent `ooo-service-policy/<trace>` and
require exactly one edge record. Compare `policy_hits` and `rsp_code_details` with the probe's HTTP
result and the expected rule, policy namespace, and set. A `default_deny` hit has no terminal rule.

### Public HTTP GeoIP client labels

The implicit label API listed `geoip.ves.io/country=CA` for Canada and
`geoip.ves.io/country=US` for the United States. The known label catalog listed
`ves.io/country=ves-io-can`. The baseline allowed the marked request and the edge recorded
`country=CA`. Every isolated request used the same IPv4 probe host and showed the same country.

The isolated HTTPS listener selected `ooo-geoip-server-key`, `ooo-guide-server-key`, and
`ooo-http-lb-geoip-client` in that order. The generated set used `DENY` by default.
The 18 qualification requests included exact, key-present, missing-key, and inequality rules.
The exact implicit selector `geoip.ves.io/country=CA` allowed all three requests. The
`ves.io/country` key matched its absence rule. The other country and both inequality cases
reached their explicit fallback denies.

The 27 comparison requests kept the caller, request markers, and ordered references fixed.
Only the server's `geoip.ves.io/country` metadata label changed. The generated virtual host
agreed with the HTTP load balancer on each key value or omission.

| Configured and generated server label | Exact client selector | Exact server selector | `label_matcher.keys` on the GeoIP key |
| --- | --- | --- | --- |
| `CA` | Allow | Fallback deny | Fallback deny |
| `US` | Allow | Fallback deny | Fallback deny |
| Key absent | Allow | Fallback deny | Fallback deny |

The 21 diagnostic requests used a second fixed policy list with additional server selection
controls. The generated virtual host carried `geoip.ves.io/country=CA`,
`ves.io/app_type=ooo-geoip-server-control`, and `ooo-geoip-server-key=CA`. The
`!geoip.ves.io/country` server selector allowed its probe, while the key-presence selector
fell through to its explicit deny. The app-type and custom server selectors each allowed
their probes. The client-country rule still allowed, and the equality rule reached its
fallback deny. Issue #29 tracks the remaining positive equality case.

All 66 isolated requests matched unique edge records. Each allow echoed the current origin
marker over trusted HTTPS. The load balancer, generated virtual host, policies, namespace, and
public DNS record were removed and verified absent. [Sanitized probe evidence](evidence/http-lb-geoip-labels.csv)

### HTTPS and TCP observations

The three HTTPS listeners received the same `order` marker. The bypass trace reported
`via_upstream` with empty policy hits. The explicit listener matched local `allow-order` and returned
HTTP 200 with an origin echo. The namespace listener matched shared `deny-order` and returned
HTTP 403 with `ext_authz_denied`.

The `lb-only` and `namespace-only` markers matched the respective local allows. The other selected list
reported `default_deny` and HTTP 403 for each marker. Both lists allowed `shared-only` through
`allow-shared-only` and both denied `no-match` by default. The rule-order checks compared
`FIRST_MATCH`, `ALLOW_OVERRIDES`, `DENY_OVERRIDES`, and the continuation from `NEXT_POLICY`.

The server-label matrix matched all 24 requests across eight cases to edge records. The local allow
logged `allow-conflict` and the shared deny logged `deny-conflict`. Changing the server label on the
allow-first namespace listener changed the response from HTTP 403 to HTTP 200 with an origin echo.
Restoring the label restored HTTP 403.

The hostname tests kept the explicit list fixed. Exact-name, exact-list, and regular-expression
selectors allowed the matching hostname. Swapping the app-type labels moved the label-based allow
to the other listener.

The earlier `ves.io/country` comparison matched all 54 requests to edge records. The GeoIP allow-list
matched the source country. The client country-label absence rule allowed, and the presence and
equality conditions fell through to `deny-otherwise`. [Country label test record](https://github.com/f5-sales-demo/order-of-operations/pull/28)

The header-insertion comparison logged `allow-unmarked` at the edge while the origin received the
inserted marker. Sending the marker from the client logged `allow-marker`. The mutual TLS test
matched the authenticated client by exact URI SAN with `client_name_matcher.exact_values`.
[Header and certificate test records](https://github.com/f5-sales-demo/order-of-operations/pull/10)

The explicit and namespace TCP listeners allowed one SNI and denied the other. Swapping the explicit
SNI selectors reversed which connection was denied. The bypass set was empty with default `ALLOW`.
Its connection record contained no policy hits even though the namespace deny included the bypass SNI.
Fifteen staged connections produced the expected client outcome. Fourteen matched unique connection
records. CDN and UDP schemas expose the same three modes. Live enforcement for those listeners remains
unverified.

## Changes and retirement

Read back the targeted objects and their references before changing the live resources. The comparison
resources carry the `order-of-operations` ownership label. The values used are
`service-policy-demo`, `service-policy-extension`, `live-header-order`, `service-policy-tcp-trace`,
`service-policy-combinations`, and `shared-server-selectors-38`. Identify the unlabelled baseline
by its namespace and resource names.

When retiring a comparison, remove its listeners first and confirm removal of their managed DNS
records. Clear only the retired namespace-list entries after confirming that no listener still uses
them. Check references before removing shared policies, pools, or health checks. The explicit and
namespace comparisons share `baseline-origin`. The HTTPS selector, header-insertion, and explicit TCP
listeners share `policy-lab-origin`. The shared origin host and system DNS zone serve other demos.

The historical configuration captures retain the detailed setup and controlled changes. Use the live
readback above to identify the staged state before replaying a configuration change.

- [Baseline configuration and troubleshooting](https://github.com/f5-sales-demo/order-of-operations/blob/7cd22f615573db671aa17d8b66725a2a2ddd1631/docs/en/baseline.mdx)
- [Policy setup, rule tests, and retirement details](https://github.com/f5-sales-demo/order-of-operations/blob/7cd22f615573db671aa17d8b66725a2a2ddd1631/docs/en/service-policies.mdx)
- [Origin-header test fixture and reversal](https://github.com/f5-sales-demo/order-of-operations/blob/7cd22f615573db671aa17d8b66725a2a2ddd1631/docs/en/experiments.mdx#service-policy-and-origin-headers)
