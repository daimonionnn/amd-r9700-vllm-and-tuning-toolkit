#!/usr/bin/env python3
"""Set an R9700's voltage offset through the running LACT daemon, without sudo or the GUI.

usage: lact_voltage_offset.py <bus e.g. 05:00.0> <mV, e.g. -120>

Talks to /run/lactd.sock (group `sudo`, mode 0660), so any admin user can run it. LACT
writes the value to the card and saves it in /etc/lact/config.yaml, and re-applies it at
boot. Check the result in sysfs (pp_od_clk_voltage → OD_VDDGFX_OFFSET): if the kernel logs
"Failed to upload overdrive table!", the card has runtime-suspended (power/control = auto);
see docs/r9700-oc-uv-findings.md.
"""
import json
import socket
import sys
import time

SOCK = "/run/lactd.sock"


def call(obj):
    s = socket.socket(socket.AF_UNIX)
    s.connect(SOCK)
    s.sendall((json.dumps(obj) + "\n").encode())
    buf = b""
    while not buf.endswith(b"\n"):
        d = s.recv(65536)
        if not d:
            break
        buf += d
    return json.loads(buf)


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    bus, mv = sys.argv[1], int(sys.argv[2])
    ids = [d["id"] for d in call({"command": "list_devices"})["data"] if d["id"].endswith(bus)]
    if len(ids) != 1:
        sys.exit(f"no single LACT GPU ends with {bus}")
    r = call({"command": "set_clocks_value",
              "args": {"id": ids[0], "command": {"type": "voltage_offset", "value": mv}}})
    if r.get("status") != "ok":
        sys.exit(f"LACT refused: {json.dumps(r.get('data'))}")
    time.sleep(1)
    r = call({"command": "confirm_pending_config", "args": {"command": "confirm"}})
    if r.get("status") != "ok":
        sys.exit(f"confirm failed: {json.dumps(r.get('data'))}")
    time.sleep(5)
    with open(f"/sys/bus/pci/devices/0000:{bus}/pp_od_clk_voltage") as f:
        lines = f.read().split()
    print(f"{bus}: OD_VDDGFX_OFFSET {lines[lines.index('OD_VDDGFX_OFFSET:') + 1]}")


if __name__ == "__main__":
    main()
