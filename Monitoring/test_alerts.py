import json
import http.client
import threading
from unittest.mock import patch
import os
from pathlib import Path
import tempfile
import time
import unittest
import uuid

import alerts
import orbit


class JobTests(unittest.TestCase):
    def test_sender_and_subscription(self):
        host, second, job = [str(uuid.uuid4()) for _ in range(3)]
        event = dict(host=host, job=job, id=str(uuid.uuid4()), phase="waiting", time=int(time.time()))
        self.assertRaises(ValueError, alerts.validate_event, dict(event, output="test"), host)
        self.assertRaises(ValueError, alerts.validate_event, event, second)
        self.assertRaises(ValueError, alerts.validate_event, dict(event, phase="wrong"), host)
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            folder = root / (".orbit-job-" + job)
            folder.mkdir()
            (folder / "status.json").write_text(json.dumps(event))
            self.assertEqual(alerts.recent_events(root, host), [event])
            self.assertEqual(alerts.recent_events(root, second), [])
            (root / (host + ".json")).write_text("{}")
            previous = os.umask(0o077)
            try:
                user = alerts.enroll(root, [host])
                config = json.loads(user.read_text())
                calls = []
                def mock(token, item):
                    calls.append(item["phase"])
                    return 200
                service = alerts.Delivery(root, mock)
                key = "Bearer " + config["key"]
                self.assertFalse(service.register("unregistered", "a" * 64))
                self.assertTrue(service.register(key, "a" * 64))
                service.process([event, event, dict(event, phase="running", id=str(uuid.uuid4()))])
                self.assertEqual(calls, ["waiting"])
                service = alerts.Delivery(root, mock)
                service.process([event, dict(event, host=second), dict(event, phase="finished", id=str(uuid.uuid4()))])
                self.assertEqual(calls, ["waiting", "finished"])
                self.assertTrue(service.register(key, None))
                service.process([dict(event, id=str(uuid.uuid4()))])
                self.assertEqual(calls, ["waiting", "finished"])
            finally:
                os.umask(previous)

    def test_private_collector_end_to_end(self):
        ident = str(uuid.uuid4())
        event = dict(host=ident, job=str(uuid.uuid4()), id=str(uuid.uuid4()), phase="waiting", time=int(time.time()))
        with tempfile.TemporaryDirectory() as folder, patch.object(orbit, "ROOT", Path(folder)):
            root = Path(folder)
            node = uuid.uuid4().hex
            (root / (ident + ".json")).write_text(json.dumps({"key": node}))
            path = alerts.enroll(root, [ident])
            path.chmod(0o600)
            pairing = json.loads(path.read_text())["key"]
            pushed = []
            with orbit.Collector(("127.0.0.1", 0), orbit.Handler) as server:
                server.fleet = orbit.Fleet()
                server.reader = uuid.uuid4().hex
                server.delivery = alerts.Delivery(root, lambda _, item: pushed.append(item) or 200)
                thread = threading.Thread(target=server.serve_forever, daemon=True)
                thread.start()

                def request(method, endpoint, auth, body=None):
                    client = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=4)
                    try:
                        client.request(method, "/v1/" + endpoint, body, {"Authorization": "Bearer " + auth})
                        response = client.getresponse()
                        return response.status, response.read()
                    finally:
                        client.close()
                try:
                    self.assertEqual(request("POST", "subscription", server.reader, "a" * 64)[0], 403)
                    self.assertEqual(request("POST", "subscription", pairing, "a" * 64)[0], 204)
                    body = json.dumps({"cpu": 32, "events": [event]})
                    self.assertEqual(request("POST", "report/" + ident, node, body)[0], 204)
                    self.assertEqual(pushed, [event])
                    status, data = request("GET", "status", server.reader)
                    self.assertEqual(status, 200)
                    self.assertEqual(json.loads(data)["reports"][ident]["events"], [event])
                    self.assertEqual(request("DELETE", "subscription", pairing)[0], 204)
                finally:
                    server.shutdown()

    def test_delta(self):
        sample = {"cpu": 60}
        event = dict(phase="running")
        self.assertTrue(orbit.changed(sample, dict(sample, events=[event])))
        fleet = orbit.Fleet()
        self.assertTrue(fleet.update("one", sample, [event]))
        self.assertEqual(fleet.snapshot()["reports"]["one"]["events"], [event])


if __name__ == "__main__":
    unittest.main()
