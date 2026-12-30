"""Download the native libraries that this product needs and no package manager delivers.

    python3 scripts/fetch_sdk.py              # for this computer
    python3 scripts/fetch_sdk.py windows-x64  # for another one: macos-arm64, macos-x86_64, linux-x86_64, linux-aarch64, windows-x64, windows-arm64

The service gets the server library, desktop apps the on-device one. Every file is checked against the release's
FILES.json. Run fetch_models.py first: desktop apps get a copy of models/. Python 3.9 or newer, no packages.
"""
import json
import platform
import shutil
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from fetch_models import DOWNLOADS, ROOT, download, get, release_version, sha256  # noqa: E402

PLATFORMS = ("macos-arm64", "macos-x86_64", "linux-x86_64", "linux-aarch64", "windows-x64", "windows-arm64")


def this_computer() -> str:
    arm = platform.machine().lower() in {"arm64", "aarch64"}
    if sys.platform == "darwin":
        return "macos-arm64" if arm else "macos-x86_64"
    if sys.platform == "win32":
        return "windows-arm64" if arm else "windows-x64"
    return "linux-aarch64" if arm else "linux-x86_64"


def main() -> None:
    target = sys.argv[1] if len(sys.argv) > 1 else this_computer()
    if target not in PLATFORMS:
        sys.exit(f"choose one of {', '.join(PLATFORMS)}")
    system = target.split("-")[0]
    base = f"{DOWNLOADS}/{release_version()}"
    with get(base + "/FILES.json") as response:
        files = {item["path"]: item for item in json.load(response)["files"]}
    wanted = {}
    if (ROOT / "app.py").is_file():
        kind = json.loads((ROOT / "project.json").read_text(encoding="utf-8")).get("kind")
        folder = "desktop" if kind == "desktop" else "lib"
        for path in files:
            if path.startswith(f"{folder}/{target}/"):
                name = path.rsplit("/", 1)[1]
                wanted[path] = ROOT / "sdk" / ("deps" if "onnxruntime" in name else "lib") / target / name
        wanted["include/identixia_face.h"] = ROOT / "sdk/include/identixia_face.h"
    else:
        hosts = ROOT / system / "sdk" if (ROOT / "pubspec.yaml").is_file() else ROOT / "desktop" / system / "lib"
        for path in files:
            if path.startswith(f"desktop/{target}/"):
                wanted[path] = hosts / path.rsplit("/", 1)[1]
    if not any("identixia_face." in path and not path.endswith(".h") for path in wanted):
        sys.exit(f"{base} has no library for {target}")
    for path, destination in wanted.items():
        if not destination.is_file() or sha256(destination) != files[path]["sha256"]:
            print(path, flush=True)
            download(f"{base}/{path}", destination, files[path])
    if not (ROOT / "app.py").is_file() and not (ROOT / "pubspec.yaml").is_file():
        if not (ROOT / "models/catalog.ixm").is_file():
            sys.exit("models/ is empty; run fetch_models.py, then this script again")
        shutil.copytree(ROOT / "models", ROOT / "desktop" / system / "models", dirs_exist_ok=True)
        print(f"put the license for this computer in desktop/{system}/: license.txt and grant.json")
    print(f"{target} is ready")


if __name__ == "__main__":
    main()
