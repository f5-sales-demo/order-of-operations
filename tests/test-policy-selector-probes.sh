#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT

cat >"$scratch/curl" <<'PY'
#!/usr/bin/env python3
import json
import sys
from urllib.parse import urlsplit

url = urlsplit(sys.argv[-1])
headers = dict(arg.split(": ", 1) for arg in sys.argv if arg.startswith("X-Order-Of-Operations-"))
marker = headers["X-Order-Of-Operations-Probe"]
_, _, order, label = url.hostname.split(".")[0].split("-")

if marker == "health":
    body = {"status": "healthy", "component": "origin-server"}
    status = 200
else:
    body = {"headers": headers}
    case = marker.split("-")[2:]
    if len(case) == 2:
        assert case[0] == order
        status = 403 if case[1] == "terminal" else 200
    else:
        shared, shared_action, local, local_action = case
        actions = {"allow": 200, "deny": 403}
        decisions = {
            "shared": actions[shared_action] if shared in ("any", label) else None,
            "local": actions[local_action] if local in ("any", label) else None,
        }
        selected_order = ("local", "shared") if order == "allow" else ("shared", "local")
        status = next((decisions[scope] for scope in selected_order if decisions[scope]), 403)
print(json.dumps(body))
print(f"{status} 0 0.001")
PY
chmod +x "$scratch/curl"

PATH="$scratch:$PATH" bash "$root/examples/verify_policy_selectors.sh" shared-labels >"$scratch/results"
python3 - "$scratch/results" <<'PY'
from collections import Counter
from itertools import product
from pathlib import Path
import sys

rows = Counter(tuple(row.split()[:2]) for row in Path(sys.argv[1]).read_text().splitlines())
expected = set()
for mode, order, label in product(("lb", "ns"), ("allow", "deny"), ("match", "miss", "omitted")):
    host = f"combo-{mode}-{order}-{label}.order-of-operations.f5-sales-demo.com"
    expected.add((host, "health"))
    expected.update((host, f"shared-label-{order}-{arm}") for arm in ("next", "terminal", "log"))
    selectors = ("any", "match", "miss")
    expected.update(
        (host, f"shared-label-{shared}-{sa}-{local}-{la}")
        for shared, sa, local, la in product(selectors, ("allow", "deny"), selectors, ("allow", "deny"))
    )
assert rows == Counter(expected), (len(rows), len(expected))
PY
printf 'Verified 432 matrix probes, 36 continuation probes, and 12 health probes with stubbed responses.\n'
