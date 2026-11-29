"""Exercise local rules and two real ENet clients using disposable trainer profiles."""
from pathlib import Path
import os
import socket
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
GODOT = os.environ.get("GODOT", "godot")
BASE = [GODOT, "--headless", "--path", str(ROOT)]
PROBE = BASE + ["res://tests/probe.tscn", "--"]


def inspect(result, output):
    if result or "SCRIPT ERROR" in output or "ERROR:" in output or "PROBE PASS" not in output:
        raise RuntimeError(output)
    return [line for line in output.splitlines() if "DIGEST" in line]


with tempfile.TemporaryDirectory() as scratch:
    def env(name):
        return {**os.environ, "XDG_DATA_HOME": str(Path(scratch) / name)}

    rules = subprocess.run(
        PROBE + ["--rules"], env=env("rules"), stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT, text=True, timeout=30)
    inspect(rules.returncode, rules.stdout)
    restored = subprocess.run(PROBE + ["--restore"], env=env("rules"), stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, text=True, timeout=15)
    inspect(restored.returncode, restored.stdout)
    print("Creator, restart, targeted field encounters, rules and progression passed.", flush=True)
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        port = str(sock.getsockname()[1])
    children = []
    try:
        server = subprocess.Popen(BASE + ["--", "--server", f"--port={port}"], env=env("host"),
                                  stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        children.append(server)
        time.sleep(1.0)
        clients = []
        for role in ("first", "second"):
            client = subprocess.Popen(PROBE + [f"--{role}", port], env=env(role),
                                      stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            clients.append(client)
            children.append(client)
        results = []
        for client in clients:
            output, _ = client.communicate(timeout=35)
            results.append(inspect(client.returncode, output))
        if len(results[0]) != 2 or results[0] != results[1]:
            raise RuntimeError(f"Client snapshots diverged: {results}")
        print("Dedicated server relayed both explorers, preserved the target and agreed on every turn and winner; both profiles reconnected.")
        server.terminate()
        server.wait(timeout=5)
        server_log = server.stdout.read()
        if "ERROR:" in server_log:
            raise RuntimeError(server_log)
        room = []
        for role in ("listen", "guest"):
            process = subprocess.Popen(PROBE + [f"--{role}", port], env=env(role),
                                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            children.append(process)
            room.append(process)
            if role == "listen":
                time.sleep(0.6)
        for process in room:
            output, _ = process.communicate(timeout=20)
            inspect(process.returncode, output)
        print("Listen-server duel, turn timeout, disconnect reward and room recovery passed.")
    finally:
        for child in children:
            if child.poll() is None:
                child.terminate()
            child.wait(timeout=5)
