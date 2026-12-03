"""Download relay events as portable NDJSON for import in the visionOS app."""
import argparse
import json
import os
import ssl
import urllib.request
from urllib.parse import urlsplit

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("output")
parser.add_argument("--url", default="http://127.0.0.1:8765")
parser.add_argument("--ca")
args = parser.parse_args()
if urlsplit(args.url).scheme != "https" and urlsplit(args.url).hostname not in ("127.0.0.1", "::1", "localhost"):
    parser.error("Remote connections require HTTPS")
cursor = 0
context = ssl.create_default_context(cafile=args.ca)
# Exclusive creation prevents overwriting an existing recording.
with open(args.output, "x", encoding="utf-8") as output:
    while True:
        request = urllib.request.Request(args.url.rstrip("/") + "/v1/events?after=" + str(cursor), headers={"Authorization": "Bearer " + os.environ["GLOBE_TOKEN"]})
        with urllib.request.urlopen(request, context=context, timeout=15) as response:
            page = json.load(response)
        for item in page["events"]:
            output.write(json.dumps(item["event"], separators=(",", ":")) + "\n")
        if not page["events"]:
            break
        cursor = page["nextCursor"]
print("Exported through cursor", cursor)
