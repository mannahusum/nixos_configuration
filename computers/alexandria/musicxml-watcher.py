#!/usr/bin/env python3
"""Turn new Paperless music documents into MusicXML with homr.

Only new documents run homr once. A later upload of a changed version keeps the
same Paperless document id, so homr does not run again. MusicXML is written to
the separate ZFS tree, never beside Paperless's media, and the source is the
original PDF (the handwritten layers stay in the file).
"""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.parse
import urllib.request

MUSIC_ROOT = "/var/lib/musicxml"
STATE = os.path.join(MUSIC_ROOT, "state", "processed.json")
HOMR = "/home/christian/homr/.venv/bin/homr"


def log(message):
    print("musicxml-watcher: " + message, flush=True)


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


def token():
    path = os.environ.get("PAPERLESS_API_TOKEN_FILE", "")
    if not path:
        return ""
    with open(path, encoding="utf-8") as handle:
        return handle.read().strip()


def url(path):
    return os.environ.get("PAPERLESS_API_URL", "https://paperless.catbertsen.de").rstrip("/") + path


def api_json(path):
    request = urllib.request.Request(url(path), headers={"Authorization": "Token " + token()})
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def api_download(path):
    request = urllib.request.Request(url(path), headers={"Authorization": "Token " + token()})
    with urllib.request.urlopen(request, timeout=180) as response:
        return response.read()


def safe_segment(value, fallback):
    value = re.sub(r"[/\\\x00-\x1f]+", " ", str(value or "")).strip()
    return value or fallback


def music_tag_id():
    payload = api_json("/api/tags/?name__iexact=Musik&page_size=1")
    for tag in payload.get("results", []):
        if str(tag.get("name", "")).lower() == "musik":
            return tag["id"]
    return None


def documents_with_tag(tag_id):
    documents = []
    page = 1
    while True:
        payload = api_json("/api/documents/?page_size=200&page=%s" % page)
        documents.extend(payload.get("results", []))
        if not payload.get("next"):
            break
        page += 1
    # A version is a descendant document. The root document already carries the
    # MusicXML, so never start homr again for a version upload.
    return [
        doc
        for doc in documents
        if tag_id in doc.get("tags", []) and not doc.get("root_document")
    ]


def target_path(document):
    created = str(document.get("created") or "unknown")
    year = created[:4] if len(created) >= 4 and created[:4].isdigit() else "unknown"
    def related_name(value, fallback):
        if isinstance(value, dict):
            return safe_segment(value.get("name"), fallback)
        return fallback

    correspondent = related_name(document.get("correspondent"), "Musik")
    document_type = related_name(document.get("document_type"), "Musik")
    title = safe_segment(document.get("title"), "document")
    return os.path.join(MUSIC_ROOT, year, correspondent, document_type, title + ".musicxml")


def run_homr(document_id):
    data = api_download("/api/documents/%s/download/?original=true" % document_id)
    with tempfile.TemporaryDirectory(prefix="musicxml-") as tmp:
        source = os.path.join(tmp, "score.pdf")
        with open(source, "wb") as handle:
            handle.write(data)
        result = subprocess.run(
            [HOMR, "--gpu", "no", source],
            cwd=tmp,
            text=True,
            capture_output=True,
        )
        if result.returncode != 0:
            log("homr failed for document %s: %s" % (document_id, (result.stderr or result.stdout).strip()))
            return None
        outputs = [name for name in os.listdir(tmp) if name.lower().endswith(".musicxml")]
        if not outputs:
            log("homr produced no MusicXML for document %s" % document_id)
            return None
        with open(os.path.join(tmp, outputs[0]), "rb") as handle:
            return handle.read()


def main():
    tag_id = music_tag_id()
    if tag_id is None:
        log("Paperless tag Musik is missing")
        return 0

    processed = read_json(STATE, {})
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    os.makedirs(MUSIC_ROOT, exist_ok=True)

    for document in documents_with_tag(tag_id):
        document_id = document["id"]
        if str(document_id) in processed:
            continue
        output = run_homr(document_id)
        if output is None:
            continue
        destination = target_path(document)
        os.makedirs(os.path.dirname(destination), exist_ok=True)
        with open(destination, "wb") as handle:
            handle.write(output)
        processed[str(document_id)] = {"path": destination}
        write_json(STATE, processed)
        log("wrote %s" % destination)

    return 0


if __name__ == "__main__":
    sys.exit(main())
