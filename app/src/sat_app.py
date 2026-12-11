import csv
import json
import os
import threading
import time
import urllib.request
from http.server import BaseHTTPRequestHandler, HTTPServer

GROUND_URL = os.getenv("GROUND_URL", "http://10.10.0.10:8080")
INTERVAL = float(os.getenv("INTERVAL", "5"))
APP_VERSION = os.getenv("APP_VERSION", "v1")
FAIL_AFTER = float(os.getenv("FAIL_AFTER", "0"))
DATA_DIR = os.getenv("DATA_DIR", "/data")

BUFFER_FILE = os.path.join(DATA_DIR, "buffer.jsonl")
LOG_FILE = os.path.join(DATA_DIR, "sat_log.csv")
START_TIME = time.time()

os.makedirs(DATA_DIR, exist_ok=True)
if not os.path.exists(LOG_FILE):
    with open(LOG_FILE, "w", newline="") as f:
        csv.writer(f).writerow(["ts", "seq", "version", "status", "buffer_len"])


def is_healthy():
    if FAIL_AFTER > 0 and (time.time() - START_TIME) >= FAIL_AFTER:
        return False
    return True


class HealthHandler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/healthz":
            code = 200 if is_healthy() else 500
            self.send_response(code)
            self.end_headers()
            self.wfile.write(b"OK" if code == 200 else b"UNHEALTHY")
        else:
            self.send_response(404)
            self.end_headers()

    def log_message(self, format, *args):
        pass


def send_batch(batch):
    req = urllib.request.Request(
        GROUND_URL,
        data=json.dumps(batch).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=2.0) as resp:
        return resp.status == 200


def load_buffer():
    if not os.path.exists(BUFFER_FILE):
        return []
    with open(BUFFER_FILE, "r") as f:
        return [json.loads(line) for line in f if line.strip()]


def save_buffer(items):
    with open(BUFFER_FILE, "w") as f:
        for item in items:
            f.write(json.dumps(item) + "\n")


def log_event(seq, status, buf_len):
    with open(LOG_FILE, "a", newline="") as f:
        csv.writer(f).writerow(
            [f"{time.time():.3f}", seq, APP_VERSION, status, buf_len]
        )


def mission_loop():
    seq = 0
    while True:
        if not is_healthy():
            log_event(seq, "UNHEALTHY", len(load_buffer()))
            time.sleep(INTERVAL)
            continue

        seq += 1
        current = {
            "seq": seq,
            "created_ts": time.time(),
            "version": APP_VERSION,
            "from_buffer": False,
        }
        buf = load_buffer()

        # 1. Intentar vaciar el búfer acumulado primero
        remaining = []
        link_up = True
        for item in buf:
            if not link_up:
                remaining.append(item)
                continue
            item["from_buffer"] = True
            try:
                send_batch(item)
            except Exception:
                link_up = False
                remaining.append(item)

        # 2. Intentar enviar el lote actual
        if link_up:
            try:
                send_batch(current)
                status = "SENT"
            except Exception:
                remaining.append(current)
                status = "BUFFERED"
        else:
            remaining.append(current)
            status = "BUFFERED"

        save_buffer(remaining)
        log_event(seq, status, len(remaining))
        print(
            f"[{APP_VERSION}] seq={seq} status={status} buffer={len(remaining)}",
            flush=True,
        )
        time.sleep(INTERVAL)


if __name__ == "__main__":
    threading.Thread(
        target=lambda: HTTPServer(("0.0.0.0", 8000), HealthHandler).serve_forever(),
        daemon=True,
    ).start()
    mission_loop()
