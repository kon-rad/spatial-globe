import copy
import json
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from http.server import ThreadingHTTPServer
from relay import Journal, APIError, make_handler, validate


def sample():
    return {"v": 1, "id": "5af75077-49df-48f5-8f94-2c6f09065cce", "layer": "example.rain", "entity": "gauge-17", "rev": 1, "op": "upsert", "observedAt": "2026-12-04T03:00:00Z", "geometry": {"type": "Point", "coordinates": [101.69, 3.14]}, "properties": {"rainMm": 2.4}, "source": {"id": "example", "quality": "synthetic"}}


class RelayTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.path = str(Path(self.temp.name) / "journal.sqlite")
        self.journal = Journal(self.path)

    def tearDown(self):
        self.temp.cleanup()

    def test_duplicate_and_restart(self):
        first = self.journal.ingest([sample()], {"example.rain"})[0]
        duplicate = Journal(self.path).ingest([sample()], {"example.rain"})[0]
        self.assertEqual(first["cursor"], duplicate["cursor"])
        self.assertEqual(duplicate["status"], "duplicate")
        self.assertEqual(len(self.journal.read(0, 10)["events"]), 1)

    def test_atomic_conflict(self):
        self.journal.ingest([sample()], {"example.rain"})
        new = dict(sample(), id="6af75077-49df-48f5-8f94-2c6f09065cce", rev=2)
        conflict = dict(sample(), rev=3)
        with self.assertRaises(APIError) as raised:
            self.journal.ingest([new, conflict], {"example.rain"})
        self.assertEqual(raised.exception.status, 409)
        self.assertEqual(len(self.journal.read(0, 10)["events"]), 1)

    def test_revision_conflict(self):
        self.journal.ingest([sample()], {"example.rain"})
        with self.assertRaises(APIError):
            self.journal.ingest([dict(sample(), id="6af75077-49df-48f5-8f94-2c6f09065cce")], {"example.rain"})

    def test_scope_and_geometry(self):
        with self.assertRaises(APIError) as raised:
            self.journal.ingest([sample()], {"other"})
        self.assertEqual(raised.exception.status, 403)
        for change in [{"v": 2}, {"rev": True}, {"observedAt": "2026-99-99T00:00:00Z"}, {"geometry": {"type": "Point", "coordinates": [181, 0]}}, {"geometry": {"type": "Polygon", "coordinates": [[[0, 0], [1, 0], [1, 1], [0, 1]]]}}]:
            with self.assertRaises(APIError):
                validate(dict(sample(), **change))

    def test_cursor_and_delete(self):
        self.journal.ingest([sample()], {"example.rain"})
        deletion = dict(sample(), id="6af75077-49df-48f5-8f94-2c6f09065cce", rev=2, op="delete")
        del deletion["geometry"]
        self.journal.ingest([deletion], {"example.rain"})
        page = self.journal.read(1, 10)
        self.assertEqual(page["nextCursor"], 2)
        self.assertEqual(page["events"][0]["event"]["op"], "delete")

    def test_http_auth_ingest_and_read(self):
        token = "a" * 32
        server = ThreadingHTTPServer(("127.0.0.1", 0), make_handler(self.journal, token, {"example.rain"}))
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        base = "http://127.0.0.1:" + str(server.server_port)
        try:
            with self.assertRaises(urllib.error.HTTPError) as raised:
                urllib.request.urlopen(base + "/v1/events")
            self.assertEqual(raised.exception.code, 401)
            raised.exception.close()
            headers = {"Authorization": "Bearer " + token, "Content-Type": "application/json"}
            request = urllib.request.Request(base + "/v1/events", data=json.dumps(sample()).encode(), headers=headers)
            with urllib.request.urlopen(request) as response:
                self.assertEqual(json.load(response)["receipts"][0]["status"], "accepted")
            request = urllib.request.Request(base + "/v1/events", headers=headers)
            with urllib.request.urlopen(request) as response:
                self.assertEqual(json.load(response)["events"][0]["event"], sample())
        finally:
            server.shutdown()
            server.server_close()
            thread.join()


if __name__ == "__main__":
    unittest.main()
