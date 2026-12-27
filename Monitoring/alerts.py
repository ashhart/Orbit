"""Optional opaque job state delivery for a private Orbit collector."""
import hmac
import json
import os
from pathlib import Path
import re
import secrets
import threading
import time
import uuid

PHASES = {"running": "Working", "waiting": "Needs input", "finished": "Turn finished", "stopped": "Turn stopped",
          "passed": "Tests passed", "failed": "Tests failed"}


def validate_event(value, host):
    if not isinstance(value, dict) or set(value) != {"id", "job", "host", "phase", "time"}:
        raise ValueError
    for key in ("id", "job", "host"):
        if not isinstance(value[key], str) or str(uuid.UUID(value[key])) != value[key]:
            raise ValueError
    if value["host"] != host or not isinstance(value["phase"], str) or value["phase"] not in PHASES:
        raise ValueError
    if type(value["time"]) != int or not -60 <= time.time() - value["time"] < 86400:
        raise ValueError
    return value


def recent_events(home, host):
    results = []
    for folder in home.glob(".orbit-job-*"):
        path = folder / "status.json"
        try:
            if folder.is_symlink() or path.is_symlink() or not path.is_file() or path.stat().st_size > 512:
                continue
            data = validate_event(json.loads(path.read_text()), host)
            if folder.name == ".orbit-job-" + data["job"]:
                results.append(data)
        except (ValueError, OSError, RecursionError):
            continue
    return sorted(results, key=lambda e: e["time"], reverse=True)[:32]


def enroll(root, hosts):
    for host in hosts:
        if not (root / (host + ".json")).is_file():
            raise SystemExit("Pair each reporting device before subscribing.")
    path = root / ("alerts-" + str(uuid.uuid4()) + ".json")
    with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as f:
        json.dump({"key": secrets.token_urlsafe(32), "hosts": hosts}, f)
    return path


class Delivery:
    def __init__(self, root, sender):
        self.root = root
        self.sender = sender
        self.lock = threading.Lock()
        self.delivered = {}
        state = root / "notification-history.json"
        if state.exists():
            self.delivered.update(json.loads(state.read_text()))

    @staticmethod
    def write(path, value):
        temporary = path.with_suffix("." + uuid.uuid4().hex + ".tmp")
        try:
            with os.fdopen(os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as f:
                json.dump(value, f)
            os.replace(temporary, path)
        finally:
            temporary.unlink(missing_ok=True)

    def records(self):
        for path in self.root.glob("alerts-*.json"):
            if path.is_symlink() or path.stat().st_mode & 0o077:
                continue
            yield path, json.loads(path.read_text())

    def register(self, authorization, token):
        if token and not re.fullmatch("[a-f0-9]{32,256}", token):
            return False
        with self.lock:
            for path, entry in self.records():
                if hmac.compare_digest(authorization.encode(), ("Bearer " + entry["key"]).encode()):
                    entry["token"] = token
                    self.write(path, entry)
                    return True
        return False

    def process(self, events):
        with self.lock:
            self.delivered = {k: stamp for k, stamp in self.delivered.items() if time.time() - stamp < 660}
            for event in events:
                if event["phase"] == "running" or time.time() - event["time"] > 600:
                    continue
                for path, entry in self.records():
                    mark = path.stem + "." + event["id"]
                    if not entry.get("token") or event["host"] not in entry["hosts"] or mark in self.delivered:
                        continue
                    try:
                        status = self.sender(entry["token"], event)
                    except Exception:
                        print("Notification delivery failed. Check the APNs configuration.", flush=True)
                        continue
                    if status == 410:
                        entry["token"] = None
                        self.write(path, entry)
                    elif status != 200:
                        print("APNs returned HTTP", status, flush=True)
                        continue
                    self.delivered[mark] = time.time()
                    self.write(self.root / "notification-history.json", self.delivered)


class ApplePush:
    def __init__(self):
        import httpx
        import jwt
        self.jwt = jwt
        self.key = Path(os.environ["ORBIT_APNS_KEY"]).read_text()
        self.team = os.environ["ORBIT_APNS_TEAM"]
        self.key_id = os.environ["ORBIT_APNS_KEY_ID"]
        self.bundle = os.getenv("ORBIT_APNS_TOPIC", "app.orbit.macremote")
        self.host = "api.push.apple.com" if os.getenv("ORBIT_APNS_PRODUCTION") == "1" else "api.sandbox.push.apple.com"
        self.client = httpx.Client(http2=True, timeout=6, trust_env=False)
        self.issued = 0
        self.token = None

    def __call__(self, token, event):
        if not self.token or time.time() - self.issued >= 2700:
            self.issued = int(time.time())
            self.token = self.jwt.encode({"iss": self.team, "iat": self.issued}, self.key,
                                         algorithm="ES256", headers={"kid": self.key_id})
        headers = {"authorization": "bearer " + self.token, "apns-topic": self.bundle, "apns-push-type": "alert",
                   "apns-expiration": str(event["time"] + 600), "apns-collapse-id": event["job"]}
        alert = {"title": "Orbit · Workspace", "body": PHASES[event["phase"]]}
        payload = {"aps": {"alert": alert, "sound": "default", "thread-id": event["job"]},
                   "orbit": json.dumps(event, separators=(",", ":"))}
        response = self.client.post(f"https://{self.host}/3/device/{token}", headers=headers, json=payload)
        return response.status_code
