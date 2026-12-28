#!/usr/bin/env python3
"""Pair one Digital Paper with the original dptrp1 workflow, then keep its data.

dptrp1 register writes ~/.config/dpt/deviceid.dat and privatekey.dat. Run this
with sudo so that the files are root-owned, then move them into the per-device
authentication directory that the sync services read.
"""

import json
import os
import shutil
import subprocess
import sys

ROOT = "/var/lib/digitalpaper"


def main():
    if len(sys.argv) < 2 or len(sys.argv) > 3:
        raise SystemExit("usage: digitalpaper-register fujitsu|readmoo [--addr host]")
    device = sys.argv[1]
    extra = sys.argv[2:]

    auth = os.path.join(ROOT, device, "auth")
    os.makedirs(auth, mode = 0o700, exist_ok = True)
    client_id = os.path.join(auth, "id.dat")
    key = os.path.join(auth, "key.dat")

    # The original, working pairing path. No --addr by default: dptrp1's own
    # discovery finds the reader and prints the PIN prompt itself. --addr is
    # passed through for a device whose mDNS name needs pinning.
    command = [os.environ.get("DPTRP1", "dptrp1"), "register"] + extra
    result = subprocess.run(command)
    if result.returncode != 0:
        raise SystemExit(result.returncode)

    home = os.path.expanduser("~")
    source = os.path.join(home, ".config", "dpt")
    source_id = os.path.join(source, "deviceid.dat")
    source_key = os.path.join(source, "privatekey.dat")
    if not (os.path.isfile(source_id) and os.path.isfile(source_key)):
        raise SystemExit("dptrp1 said success but wrote no ~/.config/dpt files")

    shutil.copy2(source_id, client_id)
    shutil.copy2(source_key, key)
    os.chmod(client_id, 0o600)
    os.chmod(key, 0o600)
    # Tug the default registration data away so the next device cannot reuse
    # one of them by accident.
    shutil.rmtree(source)
    print("paired %s; moved registration data to %s" % (device, auth))
    return 0


if __name__ == "__main__":
    sys.exit(main())
