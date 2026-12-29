#!/usr/bin/env python3
"""Local stub OpenBao server for iPhone 17 simulator UI tests (no external network required)."""

import json
import sys
import time
import urllib.parse
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

VALID_TOKEN = "stub-deyao-token"

NOW = datetime.now(timezone.utc)
EXP_30M = (NOW + timedelta(minutes=28)).strftime("%Y-%m-%dT%H:%M:%SZ")
EXP_12M = (NOW + timedelta(minutes=12)).strftime("%Y-%m-%dT%H:%M:%SZ")
CREATED = NOW.strftime("%Y-%m-%dT%H:%M:%SZ")

STATE = {
    "requests": [
        {
            "accessor": "acc-aws-prod-01",
            "status": "pending",
            "approved": False,
            "denied": False,
            "request_operation": "read",
            "request_path": "secret/data/sensitive/infra/aws",
            "request_data": {},
            "request_entity": {
                "id": "ent-antigravity",
                "name": "agent-antigravity",
                "aliases": [{"name": "agent-antigravity", "metadata": {"machine": "antigravity-vm", "role_name": "agent-antigravity"}}],
            },
            "reason": "Inspect S3 backup retention policy on jarvis4-db bucket",
            "authorizations": [],
            "creation_time": CREATED,
            "expire_time": EXP_30M,
            "ttl": 1680,
        },
        {
            "accessor": "acc-gh-emerg-02",
            "status": "pending",
            "approved": False,
            "denied": False,
            "request_operation": "update",
            "request_path": "github-emergency/token",
            "request_data": {
                "repositories": ["DE0CH/homelab-2"],
                "permissions": {"contents": "write", "pull_requests": "write"},
            },
            "request_entity": {
                "id": "ent-jarvis",
                "name": "agent-jarvis4",
                "aliases": [{"name": "agent-jarvis4", "metadata": {"machine": "jarvis4-ops", "role_name": "agent-jarvis4"}}],
            },
            "reason": "Hotfix ingress TLS manifest on main branch",
            "authorizations": [],
            "creation_time": CREATED,
            "expire_time": EXP_12M,
            "ttl": 720,
        },
        {
            "accessor": "acc-cf-zone-03",
            "status": "approved",
            "approved": True,
            "denied": False,
            "request_operation": "update",
            "request_path": "cloudflare-deyao/token",
            "request_data": {
                "permissions": ["DNS Write", "Workers Scripts Write"],
                "zones": ["deyaochen.com"],
                "ttl": "30m",
            },
            "request_entity": {
                "id": "ent-laptop",
                "name": "agent-macbook",
                "aliases": [{"name": "agent-macbook", "metadata": {"machine": "macbook-pro", "role_name": "agent-macbook"}}],
            },
            "reason": "Deploy Cloudflare Worker route update",
            "authorizations": [{"entity_id": "ent-deyao", "entity_name": "deyao"}],
            "creation_time": CREATED,
            "expire_time": EXP_30M,
            "ttl": 1400,
        },
    ],
    "secrets": {
        "open/ai-apis": {
            "data": {
                "GEMINI_API_KEY": "AIzaSy-stub-demo-gemini-key-9981",
                "TOTP_SECRET": "JBSWY3DPEHPK3PXP",
            },
            "custom_metadata": {
                "_description": "Everyday AI provider API keys and demo 2FA seed",
                "GEMINI_API_KEY": "Google AI Studio key for prototyping",
                "TOTP_SECRET": "RFC 6238 TOTP demo secret (Base32)",
            },
            "version": 2,
        },
        "open/search": {
            "data": {"EXA_API_KEY": "exa-stub-12345"},
            "custom_metadata": {
                "_description": "Web search provider keys",
                "EXA_API_KEY": "Exa neural search API token",
            },
            "version": 1,
        },
        "sensitive/infra/aws": {
            "data": {
                "AWS_ACCESS_KEY_ID": "AKIASTUBEXAMPLE00001",
                "AWS_SECRET_ACCESS_KEY": "stub-secret-access-key-value",
            },
            "custom_metadata": {
                "_description": "AWS eu-central-1 KMS & Barman S3 backup credentials",
                "AWS_ACCESS_KEY_ID": "IAM user openbao-jarvis4-kms",
                "AWS_SECRET_ACCESS_KEY": "IAM secret key",
            },
            "version": 3,
        },
        "sensitive/infra/apple-asc": {
            "data": {"ASC_KEY_ID": "2QDDAZ495K", "APPLE_APNS_KEY_ID": "RL4PDCA6K5"},
            "custom_metadata": {
                "_description": "App Store Connect Admin key & team APNs .p8 key",
                "ASC_KEY_ID": "Admin API key for cloud signing",
                "APPLE_APNS_KEY_ID": "Team-wide APNs key",
            },
            "version": 1,
        },
    },
    "devices": [],
    "registration_attempts": 0,
}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        sys.stdout.write("[stub] " + (fmt % args) + "\n")
        sys.stdout.flush()

    def send_json(self, code, obj):
        body = json.dumps(obj).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def send_html(self, code, html):
        body = html.encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def read_json(self):
        length = int(self.headers.get("Content-Length", "0") or "0")
        if length <= 0:
            return {}
        return json.loads(self.rfile.read(length).decode("utf-8"))

    def require_auth(self):
        tok = self.headers.get("X-Vault-Token", "")
        if tok != VALID_TOKEN:
            self.send_json(403, {"errors": ["bad token"]})
            return False
        return True

    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path.removeprefix("/flaky")
        qs = urllib.parse.parse_qs(parsed.query)

        if path.startswith("/ui/"):
            html = """<!doctype html>
<html><head><meta name="viewport" content="width=device-width,initial-scale=1">
<title>OpenBao Web UI</title>
<style>body{font-family:-apple-system,sans-serif;margin:16px;background:#eef0f2;color:#14171a;}
.card{background:#fff;border:1px solid #d3d8dd;padding:14px;}</style></head>
<body><div class="card"><h2>OpenBao Web UI</h2>
<p id="path-info"></p><p id="token-status">Checking shared session...</p></div>
<script>
document.getElementById('path-info').textContent = 'Route: ' + location.pathname;
var raw = localStorage.getItem('vault-token\\u26031');
if (raw) {
  var d = JSON.parse(raw);
  document.getElementById('token-status').textContent = 'Shared session active for ' + d.displayName + ' (' + (d.policies||[]).join(', ') + ')';
} else {
  document.getElementById('token-status').textContent = 'No shared session';
}
</script></body></html>"""
            self.send_html(200, html)
            return

        if path == "/v1/sys/health":
            if parsed.path.startswith("/flaky/"):
                time.sleep(10)
            self.send_json(200, {"initialized": True, "sealed": False, "standby": False, "version": "2.7.4", "cluster_name": "openbao-jarvis4"})
            return

        if path == "/v1/auth/token/lookup-self":
            if not self.require_auth():
                return
            self.send_json(200, {"data": {
                "display_name": "oidc-deyao@example.com",
                "entity_id": "ent-deyao",
                "policies": ["admin", "default"],
                "renewable": True,
                "ttl": 3540,
                "creation_ttl": 3600,
            }})
            return

        if path == "/v1/sys/control-group/requests":
            if not self.require_auth():
                return
            status_filter = (qs.get("status") or ["all"])[0]
            reqs = STATE["requests"]
            if status_filter != "all":
                reqs = [r for r in reqs if r["status"] == status_filter]
            self.send_json(200, {"data": {"keys": [r["accessor"] for r in reqs], "requests": reqs}})
            return

        if path == "/v1/sys/control-group/devices":
            if not self.require_auth():
                return
            self.send_json(200, {"data": {"apns_enabled": True, "devices": STATE["devices"]}})
            return

        if path == "/v1/sys/mounts":
            if not self.require_auth():
                return
            self.send_json(200, {"data": {
                "secret/": {"type": "kv", "description": "Per-service secrets", "options": {"version": "2"}},
            }})
            return

        if path.startswith("/v1/secret/metadata"):
            if not self.require_auth():
                return
            rel = path[len("/v1/secret/metadata"):].strip("/")
            if qs.get("list") == ["true"]:
                prefix = (rel + "/") if rel else ""
                found = set()
                for k in STATE["secrets"].keys():
                    if k.startswith(prefix):
                        rest = k[len(prefix):]
                        if "/" in rest:
                            found.add(rest.split("/", 1)[0] + "/")
                        else:
                            found.add(rest)
                if not found:
                    self.send_json(404, {"errors": []})
                    return
                self.send_json(200, {"data": {"keys": sorted(found)}})
                return
            sec = STATE["secrets"].get(rel)
            if not sec:
                self.send_json(404, {"errors": []})
                return
            self.send_json(200, {"data": {
                "current_version": sec["version"],
                "created_time": CREATED,
                "updated_time": CREATED,
                "custom_metadata": sec["custom_metadata"],
                "versions": {str(v): {"created_time": CREATED, "deletion_time": "", "destroyed": False} for v in range(1, sec["version"] + 1)},
            }})
            return

        if path.startswith("/v1/secret/data/"):
            if not self.require_auth():
                return
            rel = path[len("/v1/secret/data/"):].strip("/")
            sec = STATE["secrets"].get(rel)
            if not sec:
                self.send_json(404, {"errors": []})
                return
            self.send_json(200, {"data": {"data": sec["data"], "metadata": {"version": sec["version"]}}})
            return

        self.send_json(404, {"errors": [f"unhandled GET {path}"]})

    def do_POST(self):
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path.removeprefix("/flaky")
        body = self.read_json()

        if path == "/v1/auth/token/renew-self":
            if not self.require_auth():
                return
            self.send_json(200, {"auth": {"lease_duration": 3600, "renewable": True, "policies": ["admin", "default"]}})
            return

        if path == "/v1/sys/control-group/authorize":
            if not self.require_auth():
                return
            acc = body.get("accessor", "")
            for r in STATE["requests"]:
                if r["accessor"] == acc:
                    r["status"] = "approved"
                    r["approved"] = True
                    r["authorizations"] = [{"entity_id": "ent-deyao", "entity_name": "deyao"}]
            self.send_json(200, {"data": {"approved": True}})
            return

        if path == "/v1/sys/control-group/deny":
            if not self.require_auth():
                return
            acc = body.get("accessor", "")
            reason = body.get("reason", "")
            for r in STATE["requests"]:
                if r["accessor"] == acc:
                    r["status"] = "denied"
                    r["approved"] = False
                    r["denied"] = True
                    r["denial"] = {"timestamp": CREATED, "entity_id": "ent-deyao", "entity_name": "deyao", "reason": reason}
            self.send_json(200, {"data": {"approved": False, "denied": True}})
            return

        if path == "/v1/sys/control-group/devices":
            if not self.require_auth():
                return
            if parsed.path.startswith("/flaky/"):
                STATE["registration_attempts"] += 1
                if STATE["registration_attempts"] == 1:
                    self.send_json(503, {"errors": ["temporarily unavailable"]})
                    return
            STATE["devices"] = [{"device_id": "dev-1", "device_name": body.get("device_name", "iPhone"), "environment": body.get("environment", "production"), "updated_at": CREATED}]
            self.send_json(200, {"data": {"registered": True, "apns_enabled": True, "device_id": "dev-1", "environment": "production"}})
            return

        if path.startswith("/v1/secret/data/"):
            if not self.require_auth():
                return
            rel = path[len("/v1/secret/data/"):].strip("/")
            cur = STATE["secrets"].get(rel, {"data": {}, "custom_metadata": {}, "version": 0})
            cur["data"] = body.get("data", {})
            cur["version"] += 1
            STATE["secrets"][rel] = cur
            self.send_json(200, {"data": {"version": cur["version"]}})
            return

        self.send_json(404, {"errors": [f"unhandled POST {path}"]})

    def do_PATCH(self):
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path.removeprefix("/flaky")
        body = self.read_json()
        if path.startswith("/v1/secret/metadata/"):
            if not self.require_auth():
                return
            rel = path[len("/v1/secret/metadata/"):].strip("/")
            if rel in STATE["secrets"]:
                STATE["secrets"][rel]["custom_metadata"].update(body.get("custom_metadata", {}))
            self.send_json(204, {})
            return
        self.send_json(404, {"errors": [f"unhandled PATCH {path}"]})

    def do_DELETE(self):
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path.removeprefix("/flaky")
        if path == "/v1/sys/control-group/devices":
            STATE["devices"] = []
            self.send_json(200, {"data": {"removed": True, "apns_enabled": True}})
            return
        self.send_json(204, {})


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
    srv = ThreadingHTTPServer(("127.0.0.1", port), Handler)
    print(f"OpenBao stub listening on 127.0.0.1:{port}", flush=True)
    srv.serve_forever()
