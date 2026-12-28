#!/usr/bin/env python3
"""Copy one Paperless document back to a Digital Paper's Document/Singen.

The PDF is the original document, so Sony/readmoo handwriting layers stay in
the file. An existing remote path is overwritten in place. The export is a
manual step for moving a score from Fujitsu to readmoo.
"""

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
import urllib.request


def safe_name(value):
    value = re.sub(r"[/\\\x00-\x1f]+", " ", value).strip()
    return value or "document"

ROOT = "/var/lib/digitalpaper"


def read_json(path, default):
    try:
        with open(path, encoding="utf-8") as handle:
            return json.load(handle)
    except (FileNotFoundError, ValueError):
        return default


def api_token():
    path = os.environ.get("PAPERLESS_API_TOKEN_FILE", "")
    if not path:
        return ""
    with open(path, encoding="utf-8") as handle:
        return handle.read().strip()


def api_url(path):
    return os.environ.get("PAPERLESS_API_URL", "https://paperless.catbertsen.de").rstrip("/") + path


def api_json(path):
    request = urllib.request.Request(api_url(path), headers={"Authorization": "Token " + api_token()})
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def api_download(path):
    request = urllib.request.Request(api_url(path), headers={"Authorization": "Token " + api_token()})
    with urllib.request.urlopen(request, timeout=180) as response:
        return response.read()


def dptrp1(device, auth, *args):
    devices = read_json(os.environ.get("DPT_DEVICES_FILE", "/etc/digitalpaper/devices.json"), {})
    config = devices.get(device)
    if not config:
        raise SystemExit("unknown device %s; known: %s" % (device, ", ".join(sorted(devices))))
    command = [
        os.environ.get("DPTRP1", "dptrp1"),
        "--addr", config["addr"],
        "--client-id", auth["client_id"],
        "--key", auth["key"],
        "--yes",
        "--quiet",
    ] + list(args)
    return subprocess.run(command, text=True, capture_output=True)


def main():
    parser = argparse.ArgumentParser(description="Export a Paperless document to a Digital Paper.")
    parser.add_argument("device", choices=["fujitsu", "readmoo"], help="target Digital Paper")
    parser.add_argument("document_id", type=int, help="Paperless document id")
    parser.add_argument("--remote", help="remote PDF path below Document/ (default: Document/Singen/<title>.pdf)")
    args = parser.parse_args()

    device_root = os.path.join(ROOT, args.device)
    auth = {
        "client_id": os.path.join(device_root, "auth", "id.dat"),
        "key": os.path.join(device_root, "auth", "key.dat"),
    }
    if not (os.path.isfile(auth["client_id"]) and os.path.isfile(auth["key"])):
        raise SystemExit("device %s is not paired; run digitalpaper-register %s" % (args.device, args.device))

    document = api_json("/api/documents/%s/" % args.document_id)
    title = safe_name(document.get("title") or "document")
    remote = args.remote or ("Document/Singen/%s.pdf" % title)
    if remote.startswith("Document/"):
        remote = remote[len("Document/"):]

    data = api_download("/api/documents/%s/download/?original=true" % args.document_id)
    with tempfile.TemporaryDirectory() as tmp:
        local = os.path.join(tmp, "%s.pdf" % title)
        with open(local, "wb") as handle:
            handle.write(data)
        result = dptrp1(args.device, auth, "upload", local, remote)
        if result.returncode != 0:
            raise SystemExit("upload failed: %s" % result.stderr.strip())
    print("exported document %s to %s on %s" % (args.document_id, remote, args.device))
    return 0


if __name__ == "__main__":
    sys.exit(main())
