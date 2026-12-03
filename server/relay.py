"""Spatial Globe local relay. Python 3.11+, standard library only."""
import argparse
import datetime as dt
import hmac
import json
import math
import os
import re
import sqlite3
import ssl
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

MAX_BYTES = 1024 * 1024
MAX_EVENTS = 256


class APIError(Exception):
    def __init__(self, status, message):
        self.status = status
        self.message = message


def validate(event):
    required = {"v", "id", "layer", "entity", "rev", "op", "observedAt", "source"}
    allowed = required | {"geometry", "properties"}
    if not isinstance(event, dict) or not required <= event.keys() or event.keys() - allowed:
        raise APIError(422, "Invalid event fields")
    if type(event["v"]) is not int or event["v"] != 1:
        raise APIError(422, "Unsupported event version")
    try:
        event = dict(event, id=str(uuid.UUID(event["id"])))
    except (ValueError, TypeError, AttributeError):
        raise APIError(422, "Invalid UUID")
    for key in ("layer", "entity"):
        if not isinstance(event[key], str) or not 1 <= len(event[key].encode("utf-8")) <= 256:
            raise APIError(422, "Invalid identifier")
    if type(event["rev"]) is not int or not 1 <= event["rev"] <= 9007199254740991:
        raise APIError(422, "Invalid revision")
    try:
        timestamp = event["observedAt"]
        if not re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d+)?Z", timestamp):
            raise ValueError()
        dt.datetime.fromisoformat(timestamp.replace("Z", "+00:00"))
    except (ValueError, TypeError):
        raise APIError(422, "observedAt must be a UTC RFC3339 timestamp")
    source = event["source"]
    if not isinstance(source, dict) or any(not isinstance(source.get(key), str) or not 1 <= len(source[key].encode("utf-8")) <= 256 for key in ("id", "quality")):
        raise APIError(422, "source.id and source.quality are required")
    if not isinstance(event.get("properties", {}), dict):
        raise APIError(422, "properties must be an object")
    event.setdefault("properties", {})
    geometry = event.get("geometry")
    if event["op"] == "delete":
        if geometry is not None:
            raise APIError(422, "Delete must omit geometry")
    elif event["op"] == "upsert":
        validate_geometry(geometry)
    else:
        raise APIError(422, "Invalid operation")
    check_depth({key: value for key, value in event.items() if key != "geometry"})
    return event


def check_depth(value, depth=0):
    if depth > 16:
        raise APIError(422, "JSON nesting exceeds 16")
    if isinstance(value, dict):
        if len(value) > 256:
            raise APIError(422, "Too many object members")
        for child in value.values():
            check_depth(child, depth + 1)
    elif isinstance(value, list):
        if len(value) > 4096:
            raise APIError(422, "Too many array members")
        for child in value:
            check_depth(child, depth + 1)
    elif isinstance(value, float) and not math.isfinite(value):
        raise APIError(422, "Non-finite number")


def validate_geometry(geometry):
    if not isinstance(geometry, dict) or set(geometry) != {"type", "coordinates"}:
        raise APIError(422, "Invalid geometry")
    def point(p):
        if not isinstance(p, list) or len(p) not in (2, 3):
            raise APIError(422, "Invalid position")
        if any(type(n) not in (int, float) or not math.isfinite(n) for n in p):
            raise APIError(422, "Invalid coordinate")
        if not -180 <= p[0] <= 180 or not -90 <= p[1] <= 90:
            raise APIError(422, "Coordinate out of range")
    coords = geometry["coordinates"]
    kind = geometry["type"]
    if kind == "Point":
        point(coords)
    elif kind == "LineString":
        if not isinstance(coords, list) or not 2 <= len(coords) <= 10000:
            raise APIError(422, "Invalid line")
        for p in coords:
            point(p)
    elif kind == "Polygon":
        if not isinstance(coords, list) or not 1 <= len(coords) <= 128:
            raise APIError(422, "Invalid polygon")
        if sum(len(ring) for ring in coords if isinstance(ring, list)) > 10000:
            raise APIError(422, "Too many polygon positions")
        for ring in coords:
            if not isinstance(ring, list) or not 4 <= len(ring) <= 10000 or ring[0] != ring[-1]:
                raise APIError(422, "Polygon rings must be closed")
            for p in ring:
                point(p)
    else:
        raise APIError(422, "Unsupported geometry")


class Journal:
    def __init__(self, path):
        self.path = path
        with self.connect() as db:
            db.execute("""CREATE TABLE IF NOT EXISTS events (
                cursor INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT UNIQUE NOT NULL,
                layer TEXT NOT NULL, entity TEXT NOT NULL, rev INTEGER NOT NULL,
                accepted_at TEXT NOT NULL, body TEXT NOT NULL, revision_body TEXT NOT NULL,
                UNIQUE(layer,entity,rev))""")

    def connect(self):
        db = sqlite3.connect(self.path, timeout=10)
        db.execute("PRAGMA journal_mode=WAL")
        db.execute("PRAGMA synchronous=FULL")
        return db

    def ingest(self, events, layers):
        if not events or len(events) > MAX_EVENTS:
            raise APIError(413, "Batch must contain 1 to 256 events")
        events = [validate(event) for event in events]
        if any(event["layer"] not in layers for event in events):
            raise APIError(403, "Layer is not authorized")
        receipts = []
        with self.connect() as db:
            db.execute("BEGIN IMMEDIATE")
            for event in events:
                body = json.dumps(event, sort_keys=True, separators=(",", ":"), allow_nan=False)
                revision_body = json.dumps({k: v for k, v in event.items() if k != "id"}, sort_keys=True, separators=(",", ":"))
                row = db.execute("SELECT cursor,body,accepted_at FROM events WHERE id=?", (event["id"],)).fetchone()
                if row:
                    if row[1] != body:
                        raise APIError(409, "Event UUID already has different content")
                    receipts.append(dict(id=event["id"], cursor=row[0], acceptedAt=row[2], status="duplicate"))
                    continue
                row = db.execute("SELECT cursor,revision_body FROM events WHERE layer=? AND entity=? AND rev=?", (event["layer"], event["entity"], event["rev"])).fetchone()
                if row:
                    raise APIError(409, "Entity revision already exists; retry its original UUID")
                accepted = dt.datetime.now(dt.timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")
                cursor = db.execute("INSERT INTO events(id,layer,entity,rev,accepted_at,body,revision_body) VALUES(?,?,?,?,?,?,?)",
                                    (event["id"], event["layer"], event["entity"], event["rev"], accepted, body, revision_body)).lastrowid
                receipts.append(dict(id=event["id"], cursor=cursor, acceptedAt=accepted, status="accepted"))
        return receipts

    def read(self, after, limit):
        with self.connect() as db:
            rows = db.execute("SELECT cursor,accepted_at,body FROM events WHERE cursor>? ORDER BY cursor LIMIT ?", (after, limit)).fetchall()
        events = [dict(cursor=row[0], acceptedAt=row[1], event=json.loads(row[2])) for row in rows]
        return dict(events=events, nextCursor=events[-1]["cursor"] if events else after)


def make_handler(journal, token, layers):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass  # URLs and credentials must never enter request logs.

        def reply(self, status, body):
            encoded = json.dumps(body, allow_nan=False).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(encoded)))
            self.end_headers()
            self.wfile.write(encoded)

        def dispatch(self):
            try:
                route = urlsplit(self.path)
                if self.command == "GET" and route.path == "/v1/health":
                    return self.reply(200, {"ready": True})
                authorization = self.headers.get("Authorization", "")
                if not hmac.compare_digest(authorization, "Bearer " + token):
                    raise APIError(401, "Authentication required")
                if self.command == "GET" and route.path == "/v1/capabilities":
                    return self.reply(200, dict(versions=[1], maxEvents=MAX_EVENTS, maxBytes=MAX_BYTES, layers=sorted(layers), geometry=["Point", "LineString", "Polygon"]))
                if self.command == "GET" and route.path == "/v1/events":
                    query = parse_qs(route.query)
                    try:
                        after = int(query.get("after", ["0"])[0])
                        limit = int(query.get("limit", ["256"])[0])
                        if after < 0 or not 1 <= limit <= MAX_EVENTS:
                            raise ValueError()
                    except ValueError:
                        raise APIError(400, "Invalid cursor or limit")
                    return self.reply(200, journal.read(after, limit))
                if self.command == "POST" and route.path == "/v1/events":
                    if self.headers.get("Transfer-Encoding"):
                        raise APIError(400, "Chunked requests are unsupported")
                    try:
                        length = int(self.headers.get("Content-Length", "-1"))
                    except ValueError:
                        raise APIError(400, "Invalid Content-Length")
                    if length < 0:
                        raise APIError(400, "Content-Length required")
                    if length > MAX_BYTES:
                        raise APIError(413, "Request exceeds 1 MiB")
                    self.connection.settimeout(10)
                    raw = self.rfile.read(length)
                    if len(raw) != length:
                        raise APIError(400, "Incomplete request")
                    try:
                        if self.headers.get_content_type() == "application/x-ndjson":
                            events = [json.loads(line) for line in raw.splitlines() if line.strip()]
                        elif self.headers.get_content_type() == "application/json":
                            events = [json.loads(raw)]
                        else:
                            raise APIError(415, "Use JSON or NDJSON")
                    except (ValueError, UnicodeError, RecursionError):
                        raise APIError(400, "Malformed JSON")
                    return self.reply(200, {"receipts": journal.ingest(events, layers)})
                raise APIError(404, "Unknown endpoint")
            except APIError as error:
                self.reply(error.status, {"error": error.message})
            except (sqlite3.Error, OSError):
                self.reply(503, {"error": "Storage or connection unavailable"})

        do_GET = dispatch
        do_POST = dispatch
    return Handler


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--database", default="data/journal.sqlite")
    parser.add_argument("--cert")
    parser.add_argument("--key")
    args = parser.parse_args()
    token = os.environ.get("GLOBE_TOKEN", "")
    layers = set(filter(None, os.environ.get("GLOBE_LAYERS", "example.rain").split(",")))
    if len(token) < 32:
        parser.error("GLOBE_TOKEN must contain at least 32 characters")
    if bool(args.cert) != bool(args.key):
        parser.error("--cert and --key must be supplied together")
    if args.host not in ("127.0.0.1", "::1", "localhost") and not args.cert:
        parser.error("Non-loopback listeners require TLS --cert and --key")
    os.umask(0o077)
    os.makedirs(os.path.dirname(os.path.abspath(args.database)), exist_ok=True)
    server = ThreadingHTTPServer((args.host, args.port), make_handler(Journal(args.database), token, layers))
    if args.cert:
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.minimum_version = ssl.TLSVersion.TLSv1_2
        context.load_cert_chain(args.cert, args.key)
        server.socket = context.wrap_socket(server.socket, server_side=True)
    print("Spatial Globe relay ready", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
