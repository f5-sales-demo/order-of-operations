"""Verify the public Order of Operations baseline with Python 3 and curl."""

import json
import subprocess
import sys
from uuid import uuid4

BASE_URL = "https://order-of-operations.f5-sales-demo.com"
TRACE_HEADER = "X-Order-Of-Operations-Id"


def get(path, headers=()):
    command = [
        "curl",
        "--disable",
        "--proto",
        "=https",
        "--connect-timeout",
        "5",
        "--max-time",
        "12",
        "--max-filesize",
        "65536",
        "--fail",
        "--silent",
        "--show-error",
        "--write-out",
        "\n%{http_code}",
    ]
    for header in headers:
        command.extend(("--header", header))
    command.append(BASE_URL + path)

    completed = subprocess.run(command, capture_output=True, check=False, timeout=15)
    body, separator, status = completed.stdout.rpartition(b"\n")
    if completed.returncode != 0 or not separator or status != b"200":
        raise ValueError(
            f"{path} expected verified HTTPS 200 "
            f"(curl exit {completed.returncode}, HTTP {status.decode(errors='replace')})"
        )
    return body


def verify():
    health = json.loads(get("/health"))
    if health.get("status") != "healthy" or health.get("component") != "origin-server":
        raise ValueError("/health did not report a healthy origin")
    print("/health HTTP 200, origin reports healthy")

    trace = uuid4().hex
    echoed = json.loads(get("/httpbin/get", (f"{TRACE_HEADER}: {trace}",)))
    headers = {key.casefold(): value for key, value in echoed["headers"].items()}
    if headers.get(TRACE_HEADER.casefold()) != trace:
        raise ValueError("/httpbin/get did not echo the current correlation header")
    print("/httpbin/get HTTP 200, current correlation header echoed")

    identity = get("/whoami/").decode()
    if not any(
        line.startswith("Hostname: ") and line[10:] for line in identity.splitlines()
    ):
        raise ValueError("/whoami/ did not return an origin hostname")
    print("/whoami/ HTTP 200, origin hostname present")


if __name__ == "__main__":
    try:
        verify()
    except (
        OSError,
        subprocess.TimeoutExpired,
        AttributeError,
        KeyError,
        ValueError,
    ) as error:
        print(f"Verification failed. {error}", file=sys.stderr)
        sys.exit(1)
