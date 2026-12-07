#!/usr/bin/env python3
"""PagerDuty V3 webhook -> Hermes webhook relay.

Validates X-PagerDuty-Signature (HMAC-SHA256 of the raw body, "v1=<hex>", comma-separated during
secret rotation), keeps only incident.triggered, forwards ONLY the incident ID, re-signed with the
Hermes generic V2 scheme (hex HMAC-SHA256 of "<timestamp>.<body>"). Standard library only.
"""
import hashlib, hmac, json, os, re, threading, time, urllib.request
from collections import deque
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PD_SECRET = os.environ["PD_WEBHOOK_SECRET"].encode()
HERMES_SECRET = os.environ["HERMES_ROUTE_SECRET"].encode()
HERMES_URL = os.environ.get("HERMES_URL", "http://127.0.0.1:8644/webhooks/pagerduty-oncall")
MAX_RUNS, WINDOW = int(os.environ.get("MAX_RUNS", "10")), int(os.environ.get("WINDOW_SECONDS", "600"))
MAX_BODY = 1024 * 1024
ID_RE = re.compile(r"^[A-Z0-9]{1,32}$")
recent, lock = deque(), threading.Lock()  # forwarded-event timestamps (storm brake)


def pd_signature_ok(body: bytes, header: str) -> bool:
    expected = hmac.new(PD_SECRET, body, hashlib.sha256).hexdigest()
    sigs = [s.strip()[3:] for s in header.split(",") if s.strip().startswith("v1=")]
    return any(hmac.compare_digest(expected, s) for s in sigs)


class Relay(BaseHTTPRequestHandler):
    def _reply(self, code: int, msg: str):
        self.send_response(code)
        self.send_header("Content-Type", "text/plain")
        self.end_headers()
        self.wfile.write(msg.encode())

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        if length <= 0 or length > MAX_BODY:
            return self._reply(400, "bad body")
        body = self.rfile.read(length)
        if not pd_signature_ok(body, self.headers.get("X-PagerDuty-Signature", "")):
            return self._reply(403, "bad signature")  # 403: PagerDuty should not retry
        try:
            event = json.loads(body)["event"]
            event_type, incident_id = event["event_type"], event["data"]["id"]
            event_id = str(event["id"])[:64]
        except (ValueError, KeyError, TypeError):
            return self._reply(400, "unexpected payload")
        if event_type != "incident.triggered" or not ID_RE.match(incident_id):
            return self._reply(200, "ignored")
        now = time.time()
        with lock:
            while recent and now - recent[0] > WINDOW:
                recent.popleft()
            if len(recent) >= MAX_RUNS:
                self.log_message("storm brake: dropped %s", incident_id)
                return self._reply(200, "dropped: storm brake")
            recent.append(now)  # counts attempts, so a flapping Hermes cannot bypass the brake
        out = json.dumps({"event_type": "incident.triggered", "incident_id": incident_id}).encode()
        ts = str(int(now))
        sig = hmac.new(HERMES_SECRET, ts.encode() + b"." + out, hashlib.sha256).hexdigest()
        req = urllib.request.Request(HERMES_URL, data=out, method="POST", headers={
            "Content-Type": "application/json", "X-Webhook-Timestamp": ts,
            "X-Webhook-Signature-V2": sig, "X-Request-ID": event_id})
        try:
            with urllib.request.urlopen(req, timeout=10) as r:
                status = r.status
        except Exception as exc:  # Hermes down: 502 makes PagerDuty retry
            self.log_message("forward failed: %s", exc)
            return self._reply(502, "forward failed")
        return self._reply(200 if status < 300 else 502, f"forwarded {incident_id}")


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", int(os.environ.get("RELAY_PORT", "9000"))), Relay).serve_forever()
