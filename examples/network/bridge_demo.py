"""Offline fixture connector. Run with python3 bridge_demo.py /private/dir/read.sock."""

import argparse
import json
import os
from pathlib import Path
import socket


def unique_fields(pairs):
    fields = dict(pairs)
    if len(fields) != len(pairs):
        raise ValueError("Duplicate JSON field")
    return fields


def reply(conn, fixtures):
    # The agent half-closes its write side after one request.
    conn.settimeout(2)
    with conn.makefile("rb") as stream:
        data = stream.read(16385)
    if len(data) > 16384 or data.count(b"\n") != 1 or not data.endswith(b"\n"):
        return
    msg = json.loads(data.decode("utf-8"), object_pairs_hook=unique_fields)
    for item in fixtures:
        # Check the connector's own inventory before performing the read.
        if msg == {key: item[key] for key in ("target", "contract", "request")}:
            result = {"contract": item["contract"], "value": item["value"]}
            conn.sendall((json.dumps(result) + "\n").encode())
            return
    # Close without a value to signal an unknown read.


def serve(path):
    fixtures = json.loads(Path(__file__).with_name("responses.json").read_text())["responses"]
    os.umask(0o077)
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as listener:
        listener.bind(str(path))  # Never unlink an existing socket to take its place.
        try:
            listener.listen()
            print("Ready for local fixture reads", flush=True)
            while True:
                conn, _ = listener.accept()
                with conn:
                    try:
                        reply(conn, fixtures)
                    except (OSError, ValueError, RecursionError):
                        pass
        finally:
            path.unlink()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("socket", type=Path)
    args = parser.parse_args()
    if not args.socket.is_absolute():
        parser.error("Use an absolute socket path in a private directory")
    try:
        serve(args.socket)
    except KeyboardInterrupt:
        pass
