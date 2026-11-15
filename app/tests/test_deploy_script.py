"""scripts/deploy.sh promote: alias moves on a passing smoke test, rolls back on a failing one.

Runs the real bash script with a fake `aws` CLI (records alias moves in a file) and a local
HTTP server that pretends to be the deployed API.
"""

import json
import os
import shutil
import subprocess
import sys
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
BASH = shutil.which("bash")
pytestmark = pytest.mark.skipif(BASH is None, reason="needs bash")

FAKE_AWS = """#!/usr/bin/env bash
# get-alias -> print current version; update-alias -> store new version
state="$FAKE_STATE"
case "$2" in
  get-alias) cat "$state" ;;
  update-alias)
    for ((i=1;i<=$#;i++)); do
      [ "${!i}" = --function-version ] && j=$((i+1)) && echo "${!j}" > "$state"
    done ;;
esac
exit 0
"""


def serve(healthy: bool):
    class H(BaseHTTPRequestHandler):
        def _send(self, body, code=200):
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(json.dumps(body).encode())

        def do_GET(self):  # /health reports whatever version the fake alias points at
            version = Path(os.environ["FAKE_STATE"]).read_text().strip()
            status = "ok" if healthy or version == "1" else "degraded"
            self._send({"status": status, "model_version": "m1", "function_version": version})

        def do_POST(self):
            self._send({"decision": "flag"})

        def log_message(self, *a):
            pass

    srv = HTTPServer(("127.0.0.1", 0), H)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv


@pytest.fixture
def env(tmp_path, monkeypatch):
    bin_dir = tmp_path / "bin"
    bin_dir.mkdir()
    (bin_dir / "aws").write_text(FAKE_AWS, newline="\n")
    (bin_dir / "aws").chmod(0o755)
    state = tmp_path / "alias"
    state.write_text("1\n")
    monkeypatch.setenv("FAKE_STATE", str(state))
    e = dict(os.environ, LAMBDA_FUNCTION="fn", MODEL_BUCKET="b", SMOKE_TIMEOUT="2")
    e["PATH"] = f"{bin_dir}{os.pathsep}{e['PATH']}"
    e["PYTHON"] = sys.executable
    return e, state


def promote(e, url):
    cmd = [BASH, str(ROOT / "scripts" / "deploy.sh"), "promote", "prod", "2", url, "m1"]
    return subprocess.run(cmd, env=e, capture_output=True, text=True, timeout=60)


@pytest.mark.parametrize("healthy,code,final", [(True, 0, "2"), (False, 1, "1")])
def test_promote_moves_or_rolls_back(env, healthy, code, final):
    e, state = env
    srv = serve(healthy)
    try:
        r = promote(e, f"http://127.0.0.1:{srv.server_port}")
    finally:
        srv.shutdown()
    assert r.returncode == code, r.stdout + r.stderr
    assert state.read_text().strip() == final
    if not healthy:
        assert "rolling back to version 1" in r.stdout
