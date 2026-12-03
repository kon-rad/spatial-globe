"""Send one stable event file. Retrying the same file preserves idempotency."""
import argparse
import json
import os
import ssl
import urllib.request
from urllib.parse import urlsplit

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("file")
parser.add_argument("--url", default="http://127.0.0.1:8765")
parser.add_argument("--ca")
args = parser.parse_args()
if urlsplit(args.url).scheme != "https" and urlsplit(args.url).hostname not in ("127.0.0.1", "::1", "localhost"):
    parser.error("Remote connections require HTTPS")
with open(args.file, "rb") as source:
    body = source.read()
request = urllib.request.Request(args.url.rstrip("/") + "/v1/events", data=body, headers={
    "Authorization": "Bearer " + os.environ["GLOBE_TOKEN"], "Content-Type": "application/json"})
with urllib.request.urlopen(request, context=ssl.create_default_context(cafile=args.ca), timeout=15) as response:
    print(json.dumps(json.load(response), indent=2))
