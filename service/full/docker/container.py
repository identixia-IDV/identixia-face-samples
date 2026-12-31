"""Commands for the Identixia service container. No credentials are built in."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parent
MODELS = ROOT / "models"
DEPLOY = Path("/run/identixia")
MACHINE = Path("/etc/machine-id")


def require_file(path):
    if not path.is_file() or not os.access(path, os.R_OK) or not path.stat().st_size:
        raise SystemExit(f"Missing, empty or unreadable file: {path}")


def check_id():
    require_file(MACHINE)
    if not re.fullmatch(r"[0-9a-fA-F]{32}", MACHINE.read_text().strip()):
        raise SystemExit("Mount the Linux host /etc/machine-id read-only.")


def check_models():
    manifest = json.loads((ROOT / "models.json").read_text())
    for name, expected in manifest.items():
        path = MODELS / name
        require_file(path)
        # Support can issue a customer-specific catalog. The SDK validates it with the grant.
        if name != "catalog.ixm":
            with path.open("rb") as stream:
                if hashlib.file_digest(stream, "sha256").hexdigest() != expected:
                    raise SystemExit(f"Model checksum mismatch: {name}. Run fetch-models.")
    print(f"Verified {len(manifest)-1} model files and found catalog.ixm.")


def secret(name):
    value = os.environ.get(name)
    if not value:
        path = DEPLOY / name
        require_file(path)
        value = path.read_text().strip()
    if len(value) < 32 or not value.isascii() or not value.isprintable() or any(c.isspace() for c in value):
        raise SystemExit(f"{name} must have at least 32 printable ASCII characters without spaces.")
    os.environ[name] = value


def file_for(name):
    return DEPLOY / name if (DEPLOY / name).exists() else ROOT / name


def serve():
    check_id()
    for key in ("FACE_TOKEN", "IDENTIXIA_LIVENESS_SECRET"):
        secret(key)
    if os.environ["FACE_TOKEN"] == os.environ["IDENTIXIA_LIVENESS_SECRET"]:
        raise SystemExit("Use separate random values for the API token and liveness secret.")
    license_file, grant = file_for("license.txt"), file_for("grant.json")
    for path in (license_file, grant):
        require_file(path)
    if not license_file.read_text().strip():
        raise SystemExit("Empty license.txt")
    check_models()
    import app
    app.LICENSE, app.GRANT, app.MODELS = license_file, grant, MODELS
    # Deployment files are read-only. Replace them on the host to rotate a license.
    app.LIVENESS_CFG.pop("secret", None)
    app.LICENSE_OPERATIONS.discard("activateLicense")
    app.CONFIG["operations"] = [op for op in app.CONFIG["operations"] if op != "activateLicense"]
    print("Loading Face SDK models. The HTTP listener starts after activation.")
    app.warmup()
    if not app.READY.get("modelsReady"):
        raise SystemExit("Startup failed. Check the Docker license, machine ID, grant and model catalog.")
    def stop(*_):
        raise SystemExit(0)
    signal.signal(signal.SIGTERM, stop)
    try:
        with app.ThreadingHTTPServer(("0.0.0.0", 9470), app.Handler) as server:
            print("Identixia Face SDK is listening on port 9470.")
            server.serve_forever()
    finally:
        with app.LOCK:
            for context in app.CONTEXTS.values():
                app.SDK.close(context)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", nargs="?", default="serve",
                        choices=["serve", "machine-code", "fetch-models", "check-models", "health"])
    command = parser.parse_args().command
    if command == "machine-code":
        check_id()
        sys.exit(subprocess.call([sys.executable, "scripts/get_machine_code.py"]))
    elif command == "fetch-models":
        if not MODELS.is_dir() or not os.access(MODELS, os.W_OK):
            raise SystemExit("Mount a writable directory at /app/models.")
        code = subprocess.call([sys.executable, "scripts/fetch_models.py"])
        if code:
            sys.exit(code)
        check_models()
    elif command == "check-models":
        check_models()
    elif command == "health":
        try:
            with urlopen("http://127.0.0.1:9470/ready", timeout=5) as response:
                ready = json.load(response)
        except (OSError, ValueError):
            raise SystemExit("Service is not ready.")
        if not ready.get("modelsReady"):
            raise SystemExit("Models are not ready.")
        print("Ready")
    else:
        serve()


if __name__ == "__main__":
    main()
