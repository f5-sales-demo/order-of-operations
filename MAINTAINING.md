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
