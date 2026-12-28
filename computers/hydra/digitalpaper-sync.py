#!/usr/bin/env python3
"""Pull a Sony/readmoo Digital Paper's Document/Singen into Paperless once a day.

New PDFs are copied into Paperless's consume folder under Singen/<tag>/ so
Paperless's subdirectory-as-tags feature turns those names into tags. Changed
PDFs are uploaded as a new version of the existing document instead of becoming
a second document. A content hash, shared by every device, makes the same score
from Fujitsu and readmoo land in Paperless only once.
"""

import hashlib
import json
import mimetypes
import os
import pwd
import shutil
import subprocess
import sys
import tempfile
import urllib.parse
import urllib.request
import uuid

ROOT = "/var/lib/digitalpaper"
CONSUME = "/var/lib/paperless/consume"
REMOTE = "Document/Singen"


def log(message):
    print("digitalpaper-sync[%s] %s" % (os.environ.get("DPT_DEVICE", "?"), message), flush=True)


def read_json(path, default):
    try:
        with open(path, encoding="utf-8") as handle:
            return json.load(handle)
    except (FileNotFoundError, ValueError):
        return default


def write_json(path, value):
    tmp = path + ".new"
    with open(tmp, "w", encoding="utf-8") as handle:
        json.dump(value, handle, indent=2, sort_keys=True)
    os.replace(tmp, path)


def api_token():
    path = os.environ.get("PAPERLESS_API_TOKEN_FILE", "")
    if not path:
        return ""
    try:
        with open(path, encoding="utf-8") as handle:
            return handle.read().strip()
    except OSError:
        return ""


def api_url(path):
    return os.environ.get("PAPERLESS_API_URL", "https://paperless.catbertsen.de").rstrip("/") + path


def api_json(path):
    token = api_token()
    request = urllib.request.Request(api_url(path), headers={"Authorization": "Token " + token})
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def api_post_multipart(path, field, filename, data):
    token = api_token()
    boundary = "----digitalpaper-" + uuid.uuid4().hex
    body = bytearray()
    body.extend(("--%s\r\n" % boundary).encode())
    body.extend(("Content-Disposition: form-data; name=\"%s\"; filename=\"%s\"\r\n" % (field, filename)).encode())
    body.extend(b"Content-Type: application/pdf\r\n\r\n")
    body.extend(data)
    body.extend(("\r\n--%s--\r\n" % boundary).encode())
    request = urllib.request.Request(
        api_url(path),
        data=bytes(body),
        headers={
            "Authorization": "Token " + token,
            "Content-Type": "multipart/form-data; boundary=" + boundary,
        },
        method="POST",
    )
    with urllib.request.urlopen(request, timeout=180) as response:
        return response.read()


def dptrp1(auth, *args):
    command = [
        os.environ.get("DPTRP1", "dptrp1"),
        "--addr", os.environ["DPT_ADDR"],
        "--client-id", auth["client_id"],
        "--key", auth["key"],
        "--yes",
        "--quiet",
    ] + list(args)
    return subprocess.run(command, text=True, capture_output=True)


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def own_for_paperless(path):
    """Give the consumer's directory and file to Paperless's user.

    The sync service runs as root; Paperless must be able to read the file and
    remove it from its folder after consuming.
    """
    try:
        account = pwd.getpwnam("paperless")
    except KeyError:
        return
    directory = os.path.dirname(path)
    os.chown(directory, account.pw_uid, account.pw_gid)
    os.chmod(directory, 0o775)
    os.chown(path, account.pw_uid, account.pw_gid)
    os.chmod(path, 0o644)


def consume_path(relative):
    parts = [part for part in str(relative).replace("\\", "/").split("/") if part and part != "."]
    if parts and parts[0].lower() == "singen":
        parts = parts[1:]
    return os.path.join(CONSUME, "Singen", *parts)


def find_document_id(filename):
    try:
        payload = api_json("/api/documents/?page_size=1000&original_filename__iexact=" + urllib.parse.quote(filename))
    except Exception as error:
        log("Paperless lookup failed: %s" % error)
        return None
    results = payload.get("results", [])
    if len(results) != 1:
        return None
    return results[0]["id"]

def upload_version(document_id, path):
    with open(path, "rb") as handle:
        data = handle.read()
    api_post_multipart(
        "/api/documents/%s/update_version/" % document_id,
        "document",
        os.path.basename(path),
        data,
    )
    log("uploaded version for document %s" % document_id)


def main():
    device = os.environ.get("DPT_DEVICE", "")
    if not device:
        log("DPT_DEVICE is not set")
        return 0

    device_root = os.path.join(ROOT, device)
    auth = {
        "client_id": os.path.join(device_root, "auth", "id.dat"),
        "key": os.path.join(device_root, "auth", "key.dat"),
    }
    if not (os.path.isfile(auth["client_id"]) and os.path.isfile(auth["key"])):
        log("not paired; run digitalpaper-register %s" % device)
        return 0

    state_dir = os.path.join(device_root, "state")
    backup = os.path.join(device_root, "backup")
    os.makedirs(state_dir, exist_ok=True)
    os.makedirs(backup, exist_ok=True)

    probe = dptrp1(auth, "list-documents")
    if probe.returncode != 0:
        log("device not reachable; leaving the next daily run")
        return 0

    dptrp1(auth, "new-folder", REMOTE)
    result = dptrp1(auth, "sync", backup, REMOTE)
    if result.returncode != 0:
        log("sync failed: %s" % result.stderr.strip())
        return 0

    manifest_path = os.path.join(state_dir, "manifest.json")
    # The hash list is shared by Fujitsu and readmoo: the same score lands in
    # Paperless only once even when it is on both devices.
    shared_state = os.path.join(ROOT, "state")
    os.makedirs(shared_state, exist_ok=True)
    hashes_path = os.path.join(shared_state, "hashes.json")
    manifest = read_json(manifest_path, {})
    hashes = read_json(hashes_path, {})

    for directory, _dirs, files in os.walk(backup):
        for name in files:
            if not name.lower().endswith(".pdf"):
                continue
            path = os.path.join(directory, name)
            relative = os.path.relpath(path, backup)
            digest = sha256(path)
            old = manifest.get(relative)

            if old and old.get("sha256") == digest:
                continue

            if digest in hashes:
                log("%s already ingested from %s" % (relative, hashes[digest].get("device", "another device")))
                manifest[relative] = {"sha256": digest, "document_id": hashes[digest].get("document_id")}
                continue

            if old:
                document_id = old.get("document_id") or find_document_id(name)
                if document_id:
                    try:
                        upload_version(document_id, path)
                        hashes[digest] = {"device": device, "relative": relative, "document_id": document_id}
                        manifest[relative] = {"sha256": digest, "document_id": document_id}
                    except Exception as error:
                        log("version upload failed for %s: %s" % (relative, error))
                        continue
                else:
                    log("changed %s has no Paperless document; importing as a new one" % relative)
                    old = None

            if not old:
                destination = consume_path(relative)
                os.makedirs(os.path.dirname(destination), exist_ok=True)
                if os.path.exists(destination):
                    log("waiting for Paperless to consume %s" % relative)
                    manifest[relative] = {"sha256": digest, "document_id": None}
                    continue
                shutil.copy2(path, destination)
                own_for_paperless(destination)
                hashes[digest] = {"device": device, "relative": relative, "document_id": None}
                manifest[relative] = {"sha256": digest, "document_id": None}
                log("importing %s" % relative)

    write_json(manifest_path, manifest)
    write_json(hashes_path, hashes)
    return 0


if __name__ == "__main__":
    sys.exit(main())
