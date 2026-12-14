import csv
import json
import os
import time
from http.server import BaseHTTPRequestHandler, HTTPServer

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
CSV_FILE = os.getenv("GROUND_CSV", os.path.join(SCRIPT_DIR, "ground_received.csv"))

if not os.path.exists(CSV_FILE):
    with open(CSV_FILE, "w", newline="") as f:
        csv.writer(f).writerow(
            ["received_ts", "seq", "created_ts", "delay_s", "version", "from_buffer"]
        )


class TelemetryHandler(BaseHTTPRequestHandler):
    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        body = self.rfile.read(length)
        try:
            data = json.loads(body)
            now = time.time()
            delay = round(now - data["created_ts"], 3)
            with open(CSV_FILE, "a", newline="") as f:
                csv.writer(f).writerow(
                    [
                        f"{now:.3f}",
                        data["seq"],
                        f"{data['created_ts']:.3f}",
                        delay,
                        data["version"],
                        data.get("from_buffer", False),
                    ]
                )
            self.send_response(200)
            self.end_headers()
            self.wfile.write(b"OK")
        except Exception as e:
            self.send_response(400)
            self.end_headers()
            self.wfile.write(str(e).encode())

    def log_message(self, format, *args):
        pass  # Evita ruido excesivo en consola


if __name__ == "__main__":
    server = HTTPServer(("10.10.0.10", 8080), TelemetryHandler)
    print("Receptor de telemetría activo en http://10.10.0.10:8080", flush=True)
    server.serve_forever()
