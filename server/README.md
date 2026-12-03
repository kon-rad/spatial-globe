# Local relay

Python 3.11 or later, standard library only. This initial relay uses SQLite for transactional ingestion and ordered cursor retrieval. It is a deliberate foundation-stage substitute for the planned Swift service. The native client and portable event format remain Swift-compatible.

## Run

From the repository root, generate a token in your shell and start the server.

```sh
export GLOBE_TOKEN="$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))')"
export GLOBE_LAYERS=example.rain
python3 server/relay.py
```

Keep the token in that shell. Use a new terminal only after securely providing the same token there. The default address is http://127.0.0.1:8765. The database defaults to data/journal.sqlite, with restrictive file permissions. Stop with Ctrl-C. Restart with the same database to retain cursors and idempotency history.

```sh
python3 examples/send_event.py examples/rain-event.json
python3 examples/export_relay.py rain.ndjson
```

Open rain.ndjson using the visionOS app's import button. The export contains raw standard events, ready for GlobeCore. It captures pages through the point the reader catches up with the journal. Stop writers before exporting when an exact closed snapshot is required.

For another device, supply --host 0.0.0.0 --cert certificate.pem --key private-key.pem and connect with HTTPS. Non-loopback plaintext binding is refused. Use a trusted certificate or verify and install your own CA, then pass --ca ca.pem to the example clients. Do not disable certificate verification. Never expose this development service directly to the public internet.

## Contract

- GET /v1/health exposes only readiness.
- GET /v1/capabilities requires the bearer token and lists writable layers and limits.
- POST /v1/events accepts application/json for one event or application/x-ndjson for a batch, maximum 256 events and 1 MiB. A batch commits atomically.
- GET /v1/events?after=0&limit=256 returns ordered envelopes with cursor, acceptedAt and event, plus nextCursor. Poll using the last cursor.
- UUID retries return the original cursor. Changed content for an existing UUID or occupied entity revision returns 409.
- Wrong credentials return 401, wrong layer 403, malformed JSON 400, excessive size 413 and invalid event fields 422.

All endpoints except health require Authorization: Bearer TOKEN. This initial version has one environment-configured owner token and writable layer set. Restart to revoke or rotate. It does not yet implement per-producer tokens, expiry, rate limits, checkpoint retention, push subscriptions, cloud uploads or provider proxying. A local trusted user should operate it. The SQLite journal grows until the operator archives it.

Stop the process before copying the database for backup, or use SQLite's backup API to include committed WAL changes. Never copy only the live database file while writes continue.

## Verify

```sh
python3 -m unittest discover -s server -v
```

Tests exercise real loopback HTTP authentication and ingestion, atomic rollback, duplicates across restart, scope enforcement, invalid geometry and revision conflicts. Runtime validation supplements spec/event.schema.json with coordinate ranges, ring closure, finite numbers and nesting limits.
