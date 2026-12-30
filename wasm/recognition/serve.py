"""Serve this product on http://localhost:9473 with the headers WebAssembly threads need.

    python3 serve.py [--port 9473] [--host localhost]

The license is bound to localhost and the identixia.com domains. Python 3.9 or newer, no packages.
"""
import argparse
import http.server
from functools import partial
from pathlib import Path


class Handler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {**http.server.SimpleHTTPRequestHandler.extensions_map, ".mjs": "text/javascript", ".js": "text/javascript",
                      ".wasm": "application/wasm", ".json": "application/json", ".ixm": "application/octet-stream"}

    def end_headers(self):
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cross-Origin-Resource-Policy", "same-origin")
        self.send_header("Cache-Control", "no-cache")
        super().end_headers()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=9473)
    parser.add_argument("--host", default="localhost")
    args = parser.parse_args()
    server = http.server.ThreadingHTTPServer((args.host, args.port), partial(Handler, directory=str(Path(__file__).parent)))
    print(f"Identixia browser product on http://localhost:{args.port}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
