"""Local FaceSDK reference. No third-party dependencies."""
import http.client
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path

HOST = "127.0.0.1:9472"
ALLOWED = ('getLicenseStatus', 'detectFaces', 'assessFaceQuality', 'detectPresentationAttack', 'estimateHeadPose', 'getFaceLandmarks', 'compareFaces', 'verifyFace', 'analyzeFaces', 'estimateAge', 'getFaceAttributes', 'detectDeepfake')


class Explorer(BaseHTTPRequestHandler):
    def reply(self, status, body, mime="application/json"):
        self.send_response(status)
        self.send_header("Content-Type", mime + "; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass

    def do_GET(self):
        if self.headers.get("Host") != HOST or self.path != "/":
            return self.reply(404, b'{}')
        self.reply(200, Path(__file__).with_name("index.html").read_bytes(), "text/html")

    def do_POST(self):
        if (self.headers.get("Host") != HOST or self.path != "/run"
                or self.headers.get("Origin") != "http://" + HOST
                or self.headers.get_content_type() != "application/json"
                or self.headers.get("Transfer-Encoding")):
            return self.reply(403, b'{"error":"Use the local explorer"}')
        token = os.environ.get("FACE_TOKEN")
        if not token:
            return self.reply(503, b'{"error":"Set FACE_TOKEN in the explorer terminal and restart serve.py"}')
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if not 0 < size <= 32 * 1024 * 1024:
                raise ValueError()
            body = json.loads(self.rfile.read(size))
            if (not isinstance(body, dict) or body.get("schema") != "ix.face/1"
                    or body.get("operation") not in ALLOWED):
                raise ValueError()
        except (ValueError, TypeError, RecursionError):
            return self.reply(400, b'{"error":"Check operation, schema and 32 MiB request limit"}')
        conn = http.client.HTTPConnection("127.0.0.1", 9470, timeout=90)
        try:
            conn.request("POST", "/execute", json.dumps(body).encode(),
                         {"Content-Type": "application/json", "Authorization": "Bearer " + token})
            response = conn.getresponse()
            payload = response.read()
            self.reply(response.status, payload)
        except (OSError, http.client.HTTPException):
            self.reply(502, b'{"error":"Check Server Full on 127.0.0.1:9470 and model readiness"}')
        finally:
            conn.close()


if __name__ == "__main__":
    with ThreadingHTTPServer(("127.0.0.1", 9472), Explorer) as server:
        print("Open http://" + HOST + "/  |  Ctrl+C to stop", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
