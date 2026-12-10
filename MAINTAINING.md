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

| Namespace | List order for both modes | Explicit listeners | Namespace listeners |
| --- | --- | --- | --- |
| `ooo-combo-allow-first` | Local `ooo-combined-label-allow`, then `shared/ooo-combined-shared-deny` | `combo-lb-allow-match`, `combo-lb-allow-miss` | `combo-ns-allow-match`, `combo-ns-allow-miss` |
| `ooo-combo-deny-first` | `shared/ooo-combined-shared-deny`, then local `ooo-combined-label-allow` | `combo-lb-deny-match`, `combo-lb-deny-miss` | `combo-ns-deny-match`, `combo-ns-deny-miss` |

The `-match` listeners carry `ves.io/app_type=ooo-combined-match`. The `-miss` listeners carry
`ves.io/app_type=ooo-combined-miss`. The namespace-local allow policies target the matching label.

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

### HTTP listener modes

The isolated HTTP listener accepted and returned each standalone mode on readback. Every submission
with two mode fields was rejected. The fixture was removed after verification.

| Fields submitted | Save | Readback |
| --- | --- | --- |
| `active_service_policies` | HTTP 200 | Explicit mode |
| `service_policies_from_namespace` | HTTP 200 | Namespace mode |
| `no_service_policies` | HTTP 200 | Bypass mode |
| `active_service_policies` and `service_policies_from_namespace` | HTTP 400 | Rejected |
| `active_service_policies` and `no_service_policies` | HTTP 400 | Rejected |
| `service_policies_from_namespace` and `no_service_policies` | HTTP 400 | Rejected |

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

The public client country comparison matched all 54 requests to edge records. The GeoIP allow-list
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
and `service-policy-combinations`. Identify the unlabelled baseline by its namespace and resource
names.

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
