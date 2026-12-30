"""Identixia Face SDK service or desktop app for one product type.

sdk/lib holds the Identixia library for every desktop platform, and sdk/deps holds the libraries it loads. config.yaml next
to this file sets the model folder, license files, listening address, bearer token, and the active liveness policy.
Environment variables override it: FACE_TOKEN (bearer token) and IDENTIXIA_LIVENESS_SECRET (signing key for
liveness results, shared by every instance behind a load balancer). Desktop products open as an application. On macOS that is the native Identixia app; on Windows and Linux the workspace opens in an application window.
"""
import argparse
import base64
import hashlib
import hmac
import json
import os
import re
import secrets
import shutil
import socket
import subprocess
import sys
import threading
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from identixia_facesdk import FaceSDK, library_for
from liveness_server import OPERATIONS as LIVENESS_OPERATIONS, LivenessService, read_section

ROOT = Path(__file__).resolve().parent
CONFIG = json.loads((ROOT / "project.json").read_text())
SETTINGS = ROOT / "config.yaml"


def configured(section, key, default):
    value = read_section(SETTINGS, section).get(key, "")
    if not value:
        return default
    path = Path(os.path.expanduser(value))
    return path if path.is_absolute() else (ROOT / path).resolve()


MODELS = configured("models", "path", ROOT / "sdk/models")
GRANT = configured("license", "grant", ROOT / "grant.json")
LICENSE = configured("license", "key", ROOT / "license.txt")
if sys.platform == "win32":
    if (ROOT / "license.windows.txt").is_file():
        LICENSE = ROOT / "license.windows.txt"
    if (ROOT / "grant.windows.json").is_file():
        GRANT = ROOT / "grant.windows.json"
elif sys.platform.startswith("linux"):
    if (ROOT / "license.linux.txt").is_file():
        LICENSE = ROOT / "license.linux.txt"
    if (ROOT / "grant.linux.json").is_file():
        GRANT = ROOT / "grant.linux.json"
SERVER = read_section(SETTINGS, "server")


def write_setting(section, key, value):
    """Persist one config.yaml value without rewriting the rest of the file."""
    text = SETTINGS.read_text(encoding="utf-8") if SETTINGS.is_file() else ""
    pattern = rf"(^[ \t]*{re.escape(key)}:[ \t]*).*$"
    updated, count = re.subn(pattern, rf'\1"{value}"', text, count=1, flags=re.M)
    if count:
        SETTINGS.write_text(updated, encoding="utf-8")


def ensure_secret(section, key, env_name, minimum=32):
    current = os.environ.get(env_name) or read_section(SETTINGS, section).get(key, "")
    if current and len(current) >= minimum:
        return current
    generated = secrets.token_urlsafe(32)
    write_setting(section, key, generated)
    return generated


TOKEN = os.environ.get("FACE_TOKEN") or SERVER.get("token", "")
if not TOKEN or len(TOKEN) < 16:
    TOKEN = secrets.token_urlsafe(32)
    if SETTINGS.is_file() and "token:" in SETTINGS.read_text(encoding="utf-8"):
        write_setting("server", "token", TOKEN)
if SETTINGS.is_file() and "secret:" in SETTINGS.read_text(encoding="utf-8"):
    secret = os.environ.get("IDENTIXIA_LIVENESS_SECRET") or read_section(SETTINGS, "liveness").get("secret", "")
    if not secret or len(secret) < 32:
        secret = secrets.token_urlsafe(32)
        write_setting("liveness", "secret", secret)
    os.environ["IDENTIXIA_LIVENESS_SECRET"] = secret
LIBRARY = library_for(ROOT / "sdk")
if not LIBRARY.is_file():
    raise SystemExit(f"This product has no SDK for this computer ({LIBRARY.parent.name}). Copy lib/{LIBRARY.parent.name} from the SDK package into sdk/lib.")
SDK = FaceSDK(LIBRARY)
KIND = CONFIG.get("kind", "service")
PLATFORM = {"macos-arm64": "macOS (Apple silicon)", "macos-x86_64": "macOS (Intel)", "linux-x86_64": "Linux x86-64", "linux-aarch64": "Linux ARM64",
            "windows-x64": "Windows x64", "windows-arm64": "Windows ARM64"}.get(LIBRARY.parent.name, LIBRARY.parent.name)
LOCK = threading.Lock()
CONTEXTS = {}
METHOD_CHOICES = {"detection": (1, 2, 3), "recognition": (1, 2, 3)}


def method(name, value):
    try:
        number = int(value)
    except (TypeError, ValueError):
        number = 0
    if number not in METHOD_CHOICES[name]:
        raise ValueError(f"{name} method must be one of {', '.join(map(str, METHOD_CHOICES[name]))}")
    return number


FAMILY = read_section(SETTINGS, "models").get("family") or "server"
MOBILE = FAMILY == "mobile"
SESSIONS = {"startSession", "submitFrame", "readSessionEvents", "getBestShot", "finishSession", "cancelSession"}
METHODS = {name: method(name, os.environ.get(f"FACE_{name.upper()}_METHOD") or read_section(SETTINGS, "methods").get(name) or default)
           for name, default in (("detection", 1), ("recognition", 3))}
DETECTION = read_section(SETTINGS, "detection")
RECOGNITION = read_section(SETTINGS, "recognition")
IDENTITY = read_section(SETTINGS, "identity")
TRACKER = read_section(SETTINGS, "tracker")
LIVENESS_CFG = read_section(SETTINGS, "liveness")
READY = {"ready": False, "progress": 0.04, "message": "Starting Identixia…"}


def coerce(value):
    if isinstance(value, list):
        return value
    text = str(value).strip()
    if text.lower() in ("true", "yes", "on"):
        return True
    if text.lower() in ("false", "no", "off"):
        return False
    try:
        return int(text) if text.isdigit() or (text.startswith("-") and text[1:].isdigit()) else float(text)
    except ValueError:
        return text


def defaults():
    packed = {}
    for section, values in (("detection", DETECTION), ("recognition", RECOGNITION), ("identity", IDENTITY),
                            ("tracker", TRACKER), ("liveness", LIVENESS_CFG), ("methods", METHODS), ("runtime", read_section(SETTINGS, "runtime"))):
        packed[section] = {key: coerce(value) if section != "methods" else value for key, value in values.items()}
    return packed


def apply_defaults(request):
    operation = request.get("operation")
    options = request.get("options") if isinstance(request.get("options"), dict) else {}
    request["options"] = options
    mapping = {
        "maxFaces": DETECTION.get("maxFaces"), "minFaceSize": DETECTION.get("minFaceSize"), "precision": DETECTION.get("precision"),
        "filterThreshold": DETECTION.get("filterThreshold"), "autoOrient": DETECTION.get("autoOrient"), "faceSelection": DETECTION.get("faceSelection"),
        "threshold": RECOGNITION.get("threshold"), "topK": IDENTITY.get("topK"),
    }
    for key, value in mapping.items():
        if value not in (None, "") and key not in options:
            options[key] = coerce(value)
    if operation == "startSession":
        incoming = request.get("input") if isinstance(request.get("input"), dict) else {}
        request["input"] = incoming
        if "trackMaxMissedFrames" not in incoming and TRACKER.get("maxMissedFrames") not in (None, ""):
            incoming["trackMaxMissedFrames"] = coerce(TRACKER["maxMissedFrames"])
        if "reidentify" not in incoming and TRACKER.get("reidentify") not in (None, ""):
            incoming["reidentify"] = coerce(TRACKER["reidentify"])
        if "reidentifyThreshold" not in incoming and TRACKER.get("reidentifyThreshold") not in (None, ""):
            incoming["reidentifyThreshold"] = coerce(TRACKER["reidentifyThreshold"])
    return request


def analyze_pipeline(detection):
    return "face.analyze.v1" if detection == 1 else f"face.analyze.detect{detection}.v1"


def pipeline(operation, request):
    if MOBILE:
        if operation in {"compareFaces", "verifyFace", "extractFaceTemplate"}:
            return "mobile.verify.v1"
        if operation == "detectPresentationAttack":
            return "mobile.pad.v1"
        if operation in SESSIONS:
            return "mobile.capture.v1"
        return "mobile.inspect.v1"
    options = request.get("options") if isinstance(request.get("options"), dict) else {}
    detection = method("detection", options.pop("detectionMethod", METHODS["detection"]))
    recognition = method("recognition", options.pop("recognitionMethod", METHODS["recognition"]))
    if operation == "assessLiveness" and "frames" in request.get("input", {}).get("media", {}):
        return "face.liveness.temporal.v1"
    if operation in {"detectPresentationAttack", "detectDeepfake", "assessLiveness"}:
        return "face.liveness.v1"
    if operation in {"runWorkflow", "validateWorkflow"}:
        return f"face.onboard.method{recognition}.v1"
    if operation in {"compareFaces", "verifyFace", "extractFaceTemplate", "searchFaces", "identifyFace"} or "Gallery" in operation or operation in {"enrollFace", "listEnrollments", "removeEnrollment"}:
        return f"face.identity.method{recognition}.v1"
    return analyze_pipeline(detection)


def collect(node, parts, preferred=None):
    if isinstance(node, dict):
        if "base64" in node:
            name = preferred or ("photo" if not parts else "portrait" if len(parts) == 1 else f"frame{len(parts)}")
            parts[name] = base64.b64decode(node["base64"], validate=True)
            node.clear()
            node["part"] = name
        else:
            for key, value in node.items():
                if key == "frames" and isinstance(value, list):
                    for index, frame in enumerate(value):
                        collect(frame, parts, f"frame{index + 1}")
                else:
                    collect(value, parts, "photo" if key == "probe" else "portrait" if key == "reference" else preferred)
    elif isinstance(node, list):
        for value in node:
            collect(value, parts, preferred)


LICENSE_OPERATIONS = {"getMachineCode", "getLicenseStatus", "activateLicense"}


def license_text(request: dict) -> str:
    text = request.get("license") or (request.get("input") or {}).get("license") or ""
    return text.strip() if isinstance(text, str) else ""


def sdk_path(path):
    """The Windows 2.0.4 native loader needs an ASCII path for local files."""
    value = str(path)
    if sys.platform != "win32" or value.isascii():
        return value
    import ctypes
    from ctypes import wintypes
    short_path = ctypes.WinDLL("kernel32").GetShortPathNameW
    short_path.argtypes = [wintypes.LPCWSTR, wintypes.LPWSTR, wintypes.DWORD]
    short_path.restype = wintypes.DWORD
    buffer = ctypes.create_unicode_buffer(32768)
    length = short_path(value, buffer, len(buffer))
    if 0 < length < len(buffer) and buffer.value.isascii():
        return buffer.value
    # Some NTFS volumes have 8.3 filenames disabled.
    try:
        relative = os.path.relpath(value)
    except ValueError:  # The working directory is on another drive.
        return value
    return relative if relative.isascii() else value


def context(product):
    if product not in CONTEXTS:
        first = not CONTEXTS
        runtime = read_section(SETTINGS, "runtime")
        CONTEXTS[product] = SDK.open({
            "pipeline": product, "modelRoot": sdk_path(MODELS),
            "licenseRef": sdk_path(GRANT), "threads": int(runtime.get("threads", 2)), "device": runtime.get("device", "cpu") or "cpu"})
        if first:
            activate_saved()
    return CONTEXTS[product]


def activate_saved():
    path = LICENSE
    if path.is_file() and path.read_text().strip():
        try:
            SDK.activate(path.read_text().strip())
        except RuntimeError:
            print("license.txt was not accepted on this machine. Activate a license from the License tab.", flush=True)


def run(product, request, parts):
    with LOCK:
        return SDK.execute(context(product), request, parts)


LIVENESS = LivenessService(run, CONFIG, ROOT / "config.yaml") if LIVENESS_OPERATIONS & set(CONFIG["operations"]) else None
if LIVENESS:
    LIVENESS.ANALYZE = analyze_pipeline(METHODS["detection"])
    LIVENESS.IDENTITY = f"face.identity.method{METHODS['recognition']}.v1"


def execute(request, binding=""):
    operation = request.get("operation")
    if operation in LIVENESS_OPERATIONS:
        if LIVENESS is None or operation not in CONFIG["operations"]:
            raise ValueError("Operation is outside this product")
        return LIVENESS.handle(request, binding)
    if operation in LICENSE_OPERATIONS:
        with LOCK:
            ctx = next(iter(CONTEXTS.values()), None) or context(pipeline(CONFIG["operations"][0], {}))
            result = SDK.execute(ctx, request)
        if operation == "activateLicense" and result.get("metadata", {}).get("status") == 0:
            LICENSE.write_text(license_text(request) + "\n")
            if READY.get("ready") and not READY.get("modelsReady"):
                READY.update(ready=False, progress=0, message="Loading models")
                warmup()
        return result
    if operation not in CONFIG["operations"]:
        raise ValueError("Operation is outside this product")
    apply_defaults(request)
    parts = {}
    collect(request, parts)
    product = pipeline(operation, request)
    with LOCK:
        result = SDK.execute(context(product), request, parts)
    return result


# Gray JPEG used only to load tracking models before the first camera frame.
WARMUP_FILE = ROOT / "warmup.jpg"
WARMUP_JPEG = WARMUP_FILE.read_bytes() if WARMUP_FILE.is_file() else base64.b64decode(
    "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgy"
    "PC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCADwAUAD"
    "ASIAAhEBAxEB/8QAFAABAAAAAAAAAAAAAAAAAAAAAP/EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAUAQEAAAAAAAAAAAAAAAAAAAAA/8QAFBEBAAAA"
    "AAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
    "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
    "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
    "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
    "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
    "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA/9k="
)


def warmup():
    """Load every pipeline this product uses so later requests do not wait for models."""
    try:
        operations = set(CONFIG.get("operations") or [])
        image = base64.b64encode(WARMUP_JPEG).decode()
        pipes = []
        for operation in CONFIG.get("operations") or []:
            name = pipeline(operation, {"options": {}})
            if name not in pipes:
                pipes.append(name)
        failures = []
        for index, name in enumerate(pipes):
            READY.update(progress=(index + 1) / (len(pipes) + 2), message=f"Loading models {index + 1} of {len(pipes)}")
            try:
                with LOCK:
                    context(name)
            except Exception as error:
                failures.append(f"{name}: {error}")
        if failures:
            raise RuntimeError(failures[0])
        status = execute({"schema": "ix.face/1", "operation": "getLicenseStatus", "input": {}})
        state = status.get("result") or {}
        if not state.get("active"):
            reason = state.get("reason") or "inactive"
            READY.update(ready=True, modelsReady=False, progress=1, message="License required")
            print(f"License inactive ({reason}). Check the matching license and grant in the License tab.", flush=True)
            return
        if "startSession" in operations and "submitFrame" in operations:
            started = execute({"schema": "ix.face/1", "operation": "startSession",
                               "input": {"kind": "capture", "eventFields": ["faces.boundingBox", "faces.quality.bestShot"],
                                         "reidentify": "extractFaceTemplate" in operations or "compareFaces" in operations}})
            session = (started.get("result") or {}).get("sessionId")
            if session:
                try:
                    execute({"schema": "ix.face/1", "operation": "submitFrame",
                             "input": {"sessionId": session, "frame": {"frameSequence": 1, "timestampMs": 0,
                                                                      "image": {"base64": image}}}})
                except Exception:
                    pass
                try:
                    execute({"schema": "ix.face/1", "operation": "finishSession", "input": {"sessionId": session}})
                except Exception:
                    pass
        for operation, body in (
            ("detectFaces", {"input": {"media": {"image": {"base64": image}}}, "options": {"maxFaces": 1}}),
            ("assessFaceQuality", {"input": {"media": {"image": {"base64": image}}}, "options": {"faceSelection": "largest"},
                                   "fields": ["faces.quality.bestShot"]}),
        ):
            if operation in operations:
                try:
                    execute({"schema": "ix.face/1", "operation": operation, **body})
                except Exception:
                    pass
        if "detectPresentationAttack" in operations or "assessLiveness" in operations:
            try:
                execute({"schema": "ix.face/1", "operation": "detectPresentationAttack",
                         "input": {"media": {"image": {"base64": image}}}})
            except Exception:
                try:
                    context("face.liveness.v1")
                except Exception:
                    pass
        if "extractFaceTemplate" in operations or "compareFaces" in operations:
            try:
                if "extractFaceTemplate" in operations:
                    execute({"schema": "ix.face/1", "operation": "extractFaceTemplate",
                             "input": {"subject": {"image": {"base64": image}}},
                             "options": {"faceSelection": "largest"}})
                elif "compareFaces" in operations:
                    execute({"schema": "ix.face/1", "operation": "compareFaces",
                             "input": {"probe": {"subject": {"image": {"base64": image}}},
                                       "reference": {"subject": {"image": {"base64": image}}}},
                             "options": {"faceSelection": "largest"}})
            except Exception:
                context("mobile.verify.v1" if MOBILE else f"face.identity.method{METHODS['recognition']}.v1")
        READY.update(ready=True, modelsReady=True, progress=1, message="Ready")
        print("Models are ready.", flush=True)
    except Exception as error:
        READY.update(ready=True, modelsReady=False, progress=1, message="Model initialization failed")
        print(f"Model initialization failed ({error}). Check the model catalog, grant and SDK paths.", flush=True)


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "Identixia"
    sys_version = ""

    def send(self, code, body, mime="application/json"):
        self.send_response(code)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("X-Frame-Options", "DENY")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Permissions-Policy", "camera=(self), microphone=(), geolocation=()")
        self.end_headers()
        self.wfile.write(body)

    def trusted_host(self):
        """Desktop products answer only to this computer's own names, so a website cannot reach them by DNS rebinding."""
        if KIND != "desktop":
            return True
        host = self.headers.get("Host", "").rsplit(":", 1)[0].strip("[]").lower()
        return host in {"127.0.0.1", "localhost", "::1"}

    def do_GET(self):
        if not self.trusted_host():
            return self.send(403, b'{"error":"Unknown host"}')
        if self.path == "/config":
            # Never put the token here: behind a proxy on this computer every visitor connects from 127.0.0.1.
            payload = {**CONFIG, "methods": METHODS, "defaults": defaults(),
                       "target": f"{'Desktop application' if KIND == 'desktop' else 'Service'} · {PLATFORM}"}
            return self.send(200, json.dumps(payload).encode())
        if self.path == "/ready":
            return self.send(200, json.dumps(READY).encode())
        if self.path == "/config.yaml" and SETTINGS.is_file():
            text = SETTINGS.read_text(encoding="utf-8")
            text = re.sub(r'(^[ \t]*token:[ \t]*).*$','\\1""', text, flags=re.M)
            text = re.sub(r'(^[ \t]*secret:[ \t]*).*$','\\1""', text, flags=re.M)
            return self.send(200, text.encode(), "text/yaml; charset=utf-8")
        assets = {"/": ("index.html", "text/html; charset=utf-8"),
                  "/active.js": ("active.js", "text/javascript"),
                  "/liveness-client.js": ("liveness-client.js", "text/javascript"),
                  "/theme.css": ("theme/identixia.css", "text/css"),
                  "/logo.png": ("theme/logo.png", "image/png"),
                  "/logo-white.png": ("theme/logo-white.png", "image/png"),
                  "/favicon.png": ("theme/favicon.png", "image/png")}
        asset = assets.get(self.path)
        if not asset:
            return self.send(404, b'{"error":"Unknown route"}')
        self.send(200, (ROOT / asset[0]).read_bytes(), asset[1])

    def do_POST(self):
        if not self.trusted_host():
            return self.send(403, b'{"error":"Unknown host"}')
        # The dispatcher and the named routes of the HTTP API; the operation is always in the body.
        if self.path not in {"/execute", "/api/face/execute"} and not self.path.startswith("/api/face/v1/"):
            return self.send(404, b'{"error":"Unknown route"}')
        if not TOKEN or not hmac.compare_digest(self.headers.get("Authorization", ""), "Bearer " + TOKEN):
            return self.send(401, b'{"error":"Unauthorized"}')
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if size <= 0 or size > 32 * 1024 * 1024:
                raise ValueError("Request must be between 1 byte and 32 MB")
            request = json.loads(self.rfile.read(size))
            caller = f"{self.client_address[0]}|{self.headers.get('User-Agent', '')}|{self.headers.get('Authorization', '')}"
            result = execute(request, hashlib.sha256(caller.encode()).hexdigest())
            self.send(200, json.dumps(result).encode())
        except Exception as error:
            self.send(400, json.dumps({"error": str(error)}).encode())


def free_port(host, port):
    """port when it is free, else one the system picks."""
    with socket.socket() as probe:
        try:
            probe.bind((host, port))
            return port
        except OSError:
            probe.bind((host, 0))
            return probe.getsockname()[1]


def native_macos_app():
    """The native macOS application bundled with this desktop product, if it has been built."""
    if sys.platform != "darwin":
        return None
    named = ROOT / "Identixia.app"
    if named.is_dir():
        return named
    release = ROOT / "macos/build/Build/Products/Release"
    if release.is_dir():
        apps = sorted(release.glob("*.app"))
        if apps:
            return apps[0]
    return None


def open_window(url) -> bool:
    """Return True when an embedded window closed, False for an external browser."""
    try:
        import webview
        webview.create_window(CONFIG.get("name") or "Identixia", url, width=1280, height=860, min_size=(960, 680))
        webview.start()
        return True
    except Exception:
        pass
    candidates = {
        "darwin": ["/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", "/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
                   "/Applications/Chromium.app/Contents/MacOS/Chromium"],
        "win32": [os.path.expandvars(r"%ProgramFiles(x86)%\Microsoft\Edge\Application\msedge.exe"), os.path.expandvars(r"%ProgramFiles%\Microsoft\Edge\Application\msedge.exe"),
                  os.path.expandvars(r"%ProgramFiles%\Google\Chrome\Application\chrome.exe"), os.path.expandvars(r"%LocalAppData%\Google\Chrome\Application\chrome.exe")],
    }.get(sys.platform, [shutil.which(name) or "" for name in ("google-chrome", "chromium", "chromium-browser", "microsoft-edge")])
    profile = Path.home() / ".identixia" / "window"
    for browser in candidates:
        if browser and Path(browser).is_file():
            try:
                subprocess.Popen([browser, f"--app={url}", f"--user-data-dir={profile}", "--window-size=1360,880", "--no-first-run"],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            except OSError:
                continue
            return False
    webbrowser.open(url)
    return False


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=int(SERVER.get("port", 9470)))
    parser.add_argument("--host", default=SERVER.get("host", "127.0.0.1"), help="0.0.0.0 serves other devices on the network; set a token then")
    parser.add_argument("--no-window", action="store_true", help="desktop products: do not open the app window")
    args = parser.parse_args()
    if sys.platform == "win32" and not str(ROOT).isascii():
        # Keep relative SDK paths usable even when launched from another directory.
        os.chdir(ROOT)
    if KIND == "desktop" and sys.platform == "darwin" and not args.no_window:
        native = native_macos_app()
        if native is not None:
            print(f"Opening {native.name}", flush=True)
            subprocess.check_call(["open", str(native)])
            raise SystemExit(0)
    if KIND == "desktop":
        args.port = free_port(args.host, args.port)
        args.host = "127.0.0.1"
    if not TOKEN:
        raise SystemExit("server.token or FACE_TOKEN is required")
    if args.host not in ("127.0.0.1", "localhost", "::1"):
        print("Serving the network. Every request must send Authorization: Bearer <server.token>.", flush=True)
    server = ThreadingHTTPServer((args.host, args.port), Handler)
    url = f"http://{'127.0.0.1' if args.host in ('0.0.0.0', '::') else args.host}:{args.port}"
    print(f"{CONFIG['name']} ({PLATFORM}) at {url}", flush=True)
    if sys.stdout.isatty():
        print(f"Open {url}/#token={TOKEN} to use the workspace.", flush=True)
    else:
        print("The workspace asks for the access token: server.token in config.yaml, or FACE_TOKEN.", flush=True)
    print("Loading models...", flush=True)
    warm = threading.Thread(target=warmup, daemon=True)
    warm.start()
    try:
        if KIND == "desktop" and not args.no_window:
            worker = threading.Thread(target=server.serve_forever, daemon=True)
            worker.start()
            try:
                warm.join()
                if not open_window(f"{url}/#token={TOKEN}"):
                    # Edge and Chrome can hand the window to an existing process.
                    # The lifetime of the launching process is unrelated to the tab.
                    print(f"Workspace running at {url}. Keep this terminal open. Press Ctrl+C to stop.", flush=True)
                    while worker.is_alive():
                        worker.join(timeout=0.5)
            finally:
                server.shutdown()
                worker.join()
        else:
            server.serve_forever()
    except KeyboardInterrupt:
        print("Stopping workspace.", flush=True)
    finally:
        server.server_close()
        warm.join()
        with LOCK:
            for opened in CONTEXTS.values():
                SDK.close(opened)
