"""Download this product's models from Identixia's download server into models/.

    python3 scripts/fetch_models.py                 # download what is missing or damaged
    python3 scripts/fetch_models.py --check         # only report; exit 1 when something is missing
    python3 scripts/fetch_models.py --base URL      # another release or mirror

The file list comes from project.json. Every file is checked against the SHA-256 in the release's FILES.json.
A catalog.ixm already in models/ is kept, because it is sealed for this product. Python 3.9 or newer, no packages.
"""
import argparse
import hashlib
import json
import os
import sys
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DOWNLOADS = "https://downloads.identixia.com/facesdk"
FALLBACK_VERSION = "2.0.4"
HEADERS = {"User-Agent": "identixia-fetch-models/1"}


def release_version() -> str:
    for path in (ROOT / "config.yaml", ROOT / "assets/config.yaml"):
        if path.is_file():
            section = None
            for raw in path.read_text(encoding="utf-8").splitlines():
                line = raw.split(" #")[0].rstrip()
                if line and not line.startswith(" "):
                    section = line.rstrip(":")
                elif section == "product" and line.strip().startswith("version:"):
                    return line.split(":", 1)[1].strip().strip("\"'")
    return FALLBACK_VERSION


def project() -> dict:
    for path in (ROOT / "project.json", ROOT / "assets/project.json"):
        if path.is_file():
            return json.loads(path.read_text(encoding="utf-8"))
    sys.exit("project.json was not found next to scripts/")


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def get(url: str):
    try:
        return urllib.request.urlopen(urllib.request.Request(url, headers=HEADERS), timeout=60)
    except urllib.error.HTTPError as error:
        sys.exit(f"{url} answered HTTP {error.code}")
    except urllib.error.URLError as error:
        sys.exit(f"{url} could not be reached: {error.reason}")


def download(url: str, target: Path, entry: dict) -> None:
    target.parent.mkdir(parents=True, exist_ok=True)
    partial = target.with_name(target.name + ".part")
    digest = hashlib.sha256()
    with get(url) as response, partial.open("wb") as out:
        for block in iter(lambda: response.read(1 << 20), b""):
            digest.update(block)
            out.write(block)
    if digest.hexdigest() != entry["sha256"]:
        sys.exit(f"{url} does not match its checksum; run the script again. The partial file is {partial}")
    os.replace(partial, target)


def main() -> None:
    # Legacy Windows consoles and redirected output may use an ANSI code page.
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(errors="backslashreplace")
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--base", default=os.environ.get("IDENTIXIA_DOWNLOADS") or f"{DOWNLOADS}/{release_version()}")
    parser.add_argument("--models", type=Path, default=ROOT / "models")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    base = args.base.rstrip("/")
    wanted = project().get("modelFiles") or []
    if not wanted:
        sys.exit("project.json lists no modelFiles")
    with get(base + "/FILES.json") as response:
        files = {item["path"]: item for item in json.load(response)["files"]}
    unknown = [name for name in ["catalog.ixm", *wanted] if f"models/{name}" not in files]
    if unknown:
        sys.exit(f"{base} does not have {', '.join(unknown)}")
    todo = [name for name in wanted if not (args.models / name).is_file()
            or (args.models / name).stat().st_size != files[f"models/{name}"]["bytes"]
            or sha256(args.models / name) != files[f"models/{name}"]["sha256"]]
    present = [name for name in wanted if (args.models / name).is_file()]
    if (args.models / "catalog.ixm").is_file() and len(present) == len(wanted) and len(todo) > len(wanted) // 2:
        sys.exit(f"{args.models} holds a complete set of models from another release than {base}.\n"
                 "Its catalog and grant.json open only that set, so nothing was changed. To move to the new models, "
                 "empty the folder, run this again, and install the grant issued for them.")
    if not (args.models / "catalog.ixm").is_file():
        todo.insert(0, "catalog.ixm")
    if not todo:
        print(f"{len(wanted)} models are complete in {args.models}")
        return
    if args.check:
        sys.exit(f"missing or damaged: {', '.join(todo)}")
    for index, name in enumerate(todo, 1):
        entry = files[f"models/{name}"]
        print(f"[{index}/{len(todo)}] {name} ({entry['bytes'] / 1e6:.1f} MB)", flush=True)
        download(f"{base}/models/{name}", args.models / name, entry)
    print(f"downloaded {len(todo)} files into {args.models}")


if __name__ == "__main__":
    main()
