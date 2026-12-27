"""Isolated tests for the optional monitor. No access to saved Orbit profiles."""
import http.client
import json
from pathlib import Path
import secrets
import tempfile
import threading
import unittest
from unittest.mock import patch
import uuid

import orbit


class MonitorTests(unittest.TestCase):
    def test_change_budget(self):
        a = dict(cpu=20, ram=11, memory=32, disk=200, capacity=1000)
        self.assertTrue(orbit.changed(None, a))
        self.assertFalse(orbit.changed(a, dict(a, cpu=23, uptime=2222)))
        self.assertTrue(orbit.changed(a, dict(a, cpu=26)))
        self.assertTrue(orbit.changed(a, dict(a, ram=13)))
        self.assertTrue(orbit.changed(a, dict(a, disk=212)))
        self.assertTrue(orbit.changed(a, dict(a, battery=80)))

    def test_bounded_aggregate_data(self):
        for invalid in ({"cpu": 125}, {"cpu": True}, {"ram": 5, "memory": 0}, {"cpu": 5, "user": "demo"},
                        {"cpu": 4, "source": "example"}, {"cpu": float("nan")}, {"disk": -1}, {}):
            with self.assertRaises(ValueError):
                orbit.validate(invalid)

    def test_changes_are_deltas(self):
        fleet = orbit.Fleet()
        for _ in range(500):
            self.assertTrue(fleet.update(str(uuid.uuid4()), {"cpu": 51}))
        first = fleet.snapshot()
        self.assertEqual(len(first["reports"]), 500)
        self.assertTrue(first["complete"])
        empty = fleet.snapshot(first["cursor"], wait=0)
        self.assertFalse(empty["complete"])
        self.assertFalse(empty["reports"])
        new = str(uuid.uuid4())
        self.assertTrue(fleet.update(new, {"cpu": 72}))
        delta = fleet.snapshot(first["cursor"])
        self.assertEqual(list(delta["reports"]), [new])
        self.assertFalse(delta["complete"])
        self.assertTrue(fleet.snapshot("previous-5")["complete"])

    def test_delivery(self):
        node = str(uuid.uuid4())
        secret = secrets.token_urlsafe(32)
        with tempfile.TemporaryDirectory() as directory, patch.object(orbit, "ROOT", Path(directory)):
            (Path(directory) / (node + ".json")).write_text(json.dumps({"key": secret}))
            server = orbit.Collector(("127.0.0.1", 0), orbit.Handler)
            server.reader = secrets.token_urlsafe(32)
            server.fleet = orbit.Fleet()
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            self.addCleanup(server.server_close)
            self.addCleanup(server.shutdown)

            def request(method, path, key, data=None):
                with_connection = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=4)
                try:
                    body = json.dumps(data) if data else None
                    with_connection.request(method, path, body, {"Authorization": "Bearer " + key})
                    response = with_connection.getresponse()
                    return response.status, response.read()
                finally:
                    with_connection.close()

            post = "/v1/report/" + node
            sample = {"cpu": 34, "ram": 20, "memory": 64}
            self.assertEqual(request("POST", post, server.reader, sample)[0], 403)
            self.assertEqual(request("POST", post, secret, {"cpu": 105})[0], 400)
            self.assertEqual(request("POST", post, secret, sample)[0], 204)
            self.assertEqual(request("POST", post, secret, sample)[0], 429)
            self.assertEqual(request("GET", "/v1/status", secret)[0], 403)
            status, raw = request("GET", "/v1/status", server.reader)
            self.assertEqual(status, 200)
            self.assertEqual(json.loads(raw)["reports"][node]["values"], sample)
            self.assertNotIn(secret.encode(), raw)
            self.assertNotIn(server.reader.encode(), raw)


if __name__ == "__main__":
    unittest.main()
