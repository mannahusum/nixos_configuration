#!/usr/bin/env python3
"""Pair one Digital Paper. Run once, read the PIN shown on the device."""

import json
import os
import subprocess
import sys

ROOT = "/var/lib/digitalpaper"


def read_json(path):
    with open(path, encoding="utf-8") as handle:
        return json.load(handle)


def main():
    if len(sys.argv) != 2:
        raise SystemExit("usage: digitalpaper-register fujitsu|readmoo")
    device = sys.argv[1]
    devices = read_json(os.environ.get("DPT_DEVICES_FILE", "/etc/digitalpaper/devices.json"))
    config = devices.get(device)
    if not config:
        raise SystemExit("unknown device %s; known: %s" % (device, ", ".join(sorted(devices))))

    auth = os.path.join(ROOT, device, "auth")
    os.makedirs(auth, mode=0o700, exist_ok=True)
    key = os.path.join(auth, "key.dat")
    client_id = os.path.join(auth, "id.dat")

    pin = input("PIN shown on %s: " % device).strip()
    if not pin:
        raise SystemExit("empty PIN")

    command = [
        os.environ.get("DPTRP1", "dptrp1"),
        "--addr", config["addr"],
        "--yes",
        "register",
        key,
        client_id,
    ]
    result = subprocess.run(command, input=pin + "\n", text=True)
    if result.returncode != 0:
        raise SystemExit(result.returncode)
    os.chmod(key, 0o600)
    os.chmod(client_id, 0o600)
    print("paired %s; credentials in %s" % (device, auth))
    return 0


if __name__ == "__main__":
    sys.exit(main())
