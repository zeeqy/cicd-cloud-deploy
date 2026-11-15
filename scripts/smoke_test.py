"""Smoke test a deployed (or local) API. Stdlib only, so CI needs no install step.

python scripts/smoke_test.py URL [--model-version V] [--function-version N] [--timeout 120]

Checks: /health is ok, serves the expected model and Lambda version, and /predict flags a
textbook account-drain transfer. Retries until --timeout so a Lambda cold start isn't a failure.
Exit code 0 = pass, 1 = fail.
"""

from __future__ import annotations

import argparse
import json
import sys
import time
import urllib.request

FRAUDY = {
    "type": "TRANSFER",
    "amount": 250000,
    "oldbalance_orig": 250000,
    "oldbalance_dest": 0,
    "hour": 3,
}


def call(url: str, body: dict | None = None) -> dict:
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.loads(r.read())


def check(base: str, model_version: str | None, function_version: str | None) -> list[str]:
    problems = []
    health = call(f"{base}/health")
    if health.get("status") != "ok":
        problems.append(f"health not ok: {health}")
    if model_version and health.get("model_version") != model_version:
        problems.append(f"model {health.get('model_version')} != expected {model_version}")
    if function_version and health.get("function_version") != function_version:
        problems.append(f"lambda version {health.get('function_version')} != {function_version}")
    pred = call(f"{base}/predict", FRAUDY)
    if pred.get("decision") != "flag":
        problems.append(f"known-fraud transaction not flagged: {pred}")
    return problems


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("url")
    ap.add_argument("--model-version")
    ap.add_argument("--function-version")
    ap.add_argument("--timeout", type=int, default=120)
    a = ap.parse_args()
    base = a.url.rstrip("/")
    deadline = time.time() + a.timeout
    while True:
        try:
            problems = check(base, a.model_version, a.function_version)
        except Exception as e:  # connection refused, 5xx during cold start, bad JSON
            problems = [f"{type(e).__name__}: {e}"]
        if not problems:
            print(f"PASS {base}")
            return 0
        if time.time() > deadline:
            print(f"FAIL {base}", *problems, sep="\n  ", file=sys.stderr)
            return 1
        print("not ready:", problems[0])
        time.sleep(5)


if __name__ == "__main__":
    sys.exit(main())
