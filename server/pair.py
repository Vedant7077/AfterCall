"""Verify HTTPS endpoint, then pair this local debug install via adb stdin."""

import hashlib, json, os, subprocess, sys, urllib.request, urllib.error
from pathlib import Path
from datetime import datetime, timezone

if Path("/etc/ssl/cert.pem").exists():
    os.environ.setdefault("SSL_CERT_FILE", "/etc/ssl/cert.pem")
token = Path(".device-token").read_text().strip()
host = sys.argv[1]
expected = (
    "https://aftercall-"
    + hashlib.sha256(token.encode()).hexdigest()[:12]
    + ".vercel.app"
)
if host != expected:
    raise SystemExit("Unexpected production host")


class Direct(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


client = urllib.request.build_opener(Direct)
with client.open(host + "/health", timeout=40) as r:
    if json.load(r) != {"service": "aftercall", "ready": True}:
        raise SystemExit("Backend not ready")
url = (
    host
    + "/notes?recorded="
    + datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
)
for auth, status in [(False, 401), (True, 400)]:
    headers = {"Content-Type": "audio/mpeg"}
    if auth:
        headers["Authorization"] = "Bearer " + token
    try:
        client.open(urllib.request.Request(url, b"invalid", headers), timeout=30)
    except urllib.error.HTTPError as e:
        if e.code != status:
            raise
    else:
        raise SystemExit("Unexpected API response")
print("Health and access checks passed:", host)
subprocess.run(
    [
        "adb",
        "shell",
        "-T",
        'run-as in.vedant.aftercall sh -c "umask 077 && mkdir -p no_backup && cat > no_backup/host.json"',
    ],
    input=json.dumps(dict(host=host, token=token)).encode(),
    check=True,
)
print("Paired. Enable Cloud processing in Settings for consented test calls.")
