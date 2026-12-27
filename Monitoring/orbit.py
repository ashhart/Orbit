#!/usr/bin/env python3
"""Private Orbit metrics collector and outbound reporter for macOS and Linux."""
import argparse
import hmac
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import math
import os
from pathlib import Path
import random
import secrets
import subprocess
import threading
import time
from urllib.parse import urlsplit, parse_qs
from urllib.request import Request, build_opener, HTTPRedirectHandler
import uuid

ROOT = Path.home() / ".config" / "orbit-monitor"
READER = ROOT / "reader.key"
SAMPLE = Path(__file__).with_name("sample.sh")
FIELDS = {"cpu", "ram", "memory", "disk", "capacity", "battery", "source", "watts", "gpu", "uptime"}


def validate(data):
    if not isinstance(data, dict) or not data or data.keys() - FIELDS:
        raise ValueError
    for k, v in data.items():
        if v is None:
            continue
        if k == "source":
            if v not in ("AC", "Battery", "UPS"):
                raise ValueError
            continue
        if type(v) not in (int, float) or not 0 <= v <= 9e18 or not math.isfinite(v):
            raise ValueError
        if k in ("cpu", "battery") and v > 100:
            raise ValueError
        if k in ("ram", "memory", "capacity", "disk", "battery", "uptime") and type(v) != int:
            raise ValueError
    for used, total in (("ram", "memory"), ("disk", "capacity")):
        if data.get(used) is not None and (not data.get(total) or data[used] > data[total]):
            raise ValueError
    if not any(data.get(k) is not None for k in ("cpu", "ram", "disk")):
        raise ValueError
    return data


class Fleet:
    def __init__(self):
        self.changed = threading.Condition()
        self.generation = secrets.token_hex(8)
        self.version = 0
        self.devices = {}
        self.jobs = {}

    def update(self, device, sample, jobs=None):
        with self.changed:
            now = time.monotonic()
            if device in self.devices and now - self.devices[device][0] < 5:
                return False
            self.version += 1
            self.devices[device] = (now, self.version, sample)
            self.jobs[device] = jobs or []
            self.changed.notify_all()
            return True

    def snapshot(self, cursor=None, wait=20):
        with self.changed:
            since = None
            if cursor and cursor.startswith(self.generation + "-"):
                try:
                    since = int(cursor.split("-")[1])
                except ValueError:
                    pass
                if since is not None and not 0 <= since <= self.version:
                    since = None
            if since == self.version:
                self.changed.wait_for(lambda: self.version != since, timeout=wait)
            now = time.monotonic()
            records = {i: {"age": int(now - stamp), "values": sample}
                       for i, (stamp, version, sample) in self.devices.items()
                       if since is None or version > since}
            for host, record in records.items():
                if self.jobs.get(host):
                    record["events"] = self.jobs[host]
            return {"cursor": f"{self.generation}-{self.version}", "complete": since is None, "reports": records}


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def authorized(self, expected):
        return hmac.compare_digest(self.headers.get("Authorization", "").encode(), ("Bearer " + expected).encode())

    def do_GET(self):
        url = urlsplit(self.path)
        if url.path != "/v1/status" or not self.authorized(self.server.reader):
            return self.send_error(403)
        cursor = parse_qs(url.query).get("cursor", [None])[0]
        payload = self.server.fleet.snapshot(cursor)
        raw = json.dumps(payload, separators=(",", ":"), allow_nan=False).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def subscription(self, remove):
        delivery = getattr(self.server, "delivery", None)
        if not delivery or self.path != "/v1/subscription":
            return self.send_error(404)
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not remove and not 32 <= size <= 256:
                raise ValueError
            token = None if remove else self.rfile.read(size).decode("ascii")
            if not delivery.register(self.headers.get("Authorization", ""), token):
                return self.send_error(403)
        except (ValueError, OSError):
            return self.send_error(400)
        self.send_response(204)
        self.end_headers()

    def do_DELETE(self):
        self.subscription(True)

    def do_POST(self):
        if self.path == "/v1/subscription":
            return self.subscription(False)
        try:
            ident = str(uuid.UUID(self.path.rsplit("/", 1)[-1]))
            if self.path != "/v1/report/" + ident:
                raise ValueError
            config = json.loads((ROOT / (ident + ".json")).read_text())
            if not self.authorized(config["key"]):
                raise ValueError
        except (OSError, ValueError, KeyError):
            return self.send_error(403)
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size <= 12288 or self.headers.get("Transfer-Encoding"):
                raise ValueError
            raw = json.loads(self.rfile.read(size))
            jobs = raw.pop("events", []) if isinstance(raw, dict) else []
            if not isinstance(jobs, list) or len(jobs) > 32:
                raise ValueError
            if jobs:
                from alerts import validate_event
                jobs = [validate_event(job, ident) for job in jobs]
            values = validate(raw)
        except (ValueError, RecursionError, TypeError):
            return self.send_error(400)
        if not self.server.fleet.update(ident, values, jobs):
            return self.send_error(429)
        delivery = getattr(self.server, "delivery", None)
        if delivery and jobs:
            delivery.process(jobs)
        self.send_response(204)
        self.end_headers()


class Collector(ThreadingHTTPServer):
    request_queue_size = 128

    def get_request(self):
        sock, address = super().get_request()
        sock.settimeout(30)
        return sock, address


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def sampled():
    raw = subprocess.check_output(["/bin/sh", str(SAMPLE)], timeout=10, stderr=subprocess.DEVNULL)
    return validate(json.loads(raw))


def changed(old, new):
    if old is None or old.get("events") != new.get("events"):
        return True
    for k in ("battery", "source"):
        if new.get(k) != old.get(k):
            return True
    for key, total, delta in (("cpu", None, 5), ("ram", "memory", 3), ("disk", "capacity", 1),
                              ("watts", None, 3), ("gpu", None, 5)):
        a, b = old.get(key), new.get(key)
        if a is None or b is None:
            if a != b:
                return True
        elif abs(a - b) * (100 / new[total] if total else 1) >= delta:
            return True
    return False


def report(path, endpoint, once, jobs=False):
    dest = urlsplit(endpoint)
    if dest.scheme != "https" or not dest.hostname or dest.username or dest.password or dest.query or dest.fragment:
        raise SystemExit("Use the private collector's HTTPS base URL.")
    if path.stat().st_mode & 0o077:
        raise SystemExit("Only the current account should read the device file. Use chmod 600.")
    config = json.loads(path.read_text())
    ident = str(uuid.UUID(config["id"]))
    url = endpoint.rstrip("/") + "/v1/report/" + ident
    opener = build_opener(NoRedirect)
    previous, last, delay = None, 0, 15
    while True:
        try:
            current = sampled()
            if jobs:
                from alerts import recent_events
                current["events"] = recent_events(Path.home(), ident)
            if changed(previous, current) or time.monotonic() - last >= 60:
                headers = {"Authorization": "Bearer " + config["key"], "Content-Type": "application/json"}
                req = Request(url, data=json.dumps(current, separators=(",", ":")).encode(), headers=headers)
                with opener.open(req, timeout=10) as response:
                    if response.status != 204:
                        raise ValueError
                previous, last = current, time.monotonic()
            delay = 15
        except (OSError, ValueError, subprocess.SubprocessError):
            if once:
                raise SystemExit("Delivery failed. Check HTTPS, device pairing and collector availability.")
            delay = min(120, delay * 2)
        if once:
            return
        time.sleep(delay * random.uniform(0.9, 1.1))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("init")
    commands.add_parser("sample")
    server_options = commands.add_parser("serve")
    server_options.add_argument("--port", type=int, default=8765)
    server_options.add_argument("--push", action="store_true")
    commands.add_parser("enroll").add_argument("ids", type=uuid.UUID, nargs="+")
    commands.add_parser("pair").add_argument("id", type=uuid.UUID)
    sender = commands.add_parser("report")
    sender.add_argument("file", type=Path)
    sender.add_argument("url")
    sender.add_argument("--once", action="store_true")
    sender.add_argument("--jobs", action="store_true")
    args = parser.parse_args()
    os.umask(0o077)
    if args.command == "sample":
        print(json.dumps(sampled()))
    elif args.command == "init":
        ROOT.mkdir(parents=True, exist_ok=True, mode=0o700)
        if not READER.exists():
            with READER.open("x") as f:
                f.write(secrets.token_urlsafe(32))
        print("Read-only key saved to", READER)
    elif args.command == "pair":
        ident = str(args.id)
        path = ROOT / (ident + ".json")
        if path.exists():
            raise SystemExit("Already paired. Use the existing file or revoke it first.")
        with path.open("x") as f:
            json.dump({"id": ident, "key": secrets.token_urlsafe(32)}, f)
        print("Device file saved to", path)
    elif args.command == "enroll":
        from alerts import enroll
        path = enroll(ROOT, [str(item) for item in args.ids])
        print("Private subscription file saved to", path)
    elif args.command == "serve":
        with Collector(("127.0.0.1", args.port), Handler) as server:
            server.reader = READER.read_text().strip()
            if len(server.reader) < 32:
                raise SystemExit("Invalid read-only key.")
            server.fleet = Fleet()
            if args.push:
                from alerts import Delivery, ApplePush
                server.delivery = Delivery(ROOT, ApplePush())
            server.serve_forever()
    else:
        report(args.file, args.url, args.once, args.jobs)


if __name__ == "__main__":
    main()
