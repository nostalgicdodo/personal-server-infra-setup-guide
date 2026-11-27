"""Applies Server Room settings that the Control Room may only request, never set itself."""

import json
import subprocess
import sys
import time

PROJECT = "rooms"


def incus(*args):
    return subprocess.run(["incus", *args], check=True, capture_output=True, text=True).stdout


def desired_low_level(config):
    swap = config.get("user.room.swap")
    if swap in ("true", "false"):
        return {"limits.memory.swap": swap}
    return {}


def sync_once():
    for room in json.loads(incus("list", "--project", PROJECT, "--format", "json")):
        config = room.get("config", {})
        changes = {key: value for key, value in desired_low_level(config).items() if config.get(key) != value}
        if changes:
            incus("config", "set", room["name"], "--project", PROJECT, *(f"{k}={v}" for k, v in changes.items()))
            print(f"{room['name']}: applied {changes}", flush=True)


def main():
    interval = float(sys.argv[1]) if len(sys.argv) > 1 else 5
    while True:
        try:
            sync_once()
        except subprocess.CalledProcessError as error:
            print(f"room-sync: {error.stderr.strip()}", file=sys.stderr, flush=True)
        time.sleep(interval)


if __name__ == "__main__":
    main()
