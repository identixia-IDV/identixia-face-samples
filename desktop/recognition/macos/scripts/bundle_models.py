"""Copy the models this product needs into the app, from the folder config.yaml names.

    python3 scripts/bundle_models.py <destination>

Reads models.path from config.yaml and the model list from project.json, both next to this script's
folder. Files are cloned where the file system allows it and skipped when they are already current.
"""
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parents[1]


def product_file(name: str) -> Path:
    """config.yaml and project.json are in the product folder, in Flutter products in assets/."""
    return HERE / name if (HERE / name).is_file() else HERE / "assets" / name


def models_path() -> Path:
    section = None
    for raw in product_file("config.yaml").read_text().splitlines():
        line = raw.split(" #")[0].rstrip()
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if not line.startswith(" "):
            section = line.rstrip(":").strip()
        elif section == "models" and line.strip().startswith("path:"):
            value = line.split(":", 1)[1].strip().strip("\"'")
            path = Path(os.path.expanduser(value))
            return path if path.is_absolute() else (HERE / path).resolve()
    sys.exit("config.yaml has no models.path")


def main() -> None:
    destination = Path(sys.argv[1])
    source = models_path()
    files = json.loads(product_file("project.json").read_text()).get("modelFiles", [])
    wanted = ["catalog.ixm", *files]
    missing = [name for name in wanted if not (source / name).is_file()]
    if missing:
        sys.exit(f"{source} is missing {len(missing)} model files, for example {missing[0]}")
    destination.mkdir(parents=True, exist_ok=True)
    keep = set()
    for name in wanted:
        src, dst = source / name, destination / name
        keep.add(dst)
        if dst.is_file() and dst.stat().st_size == src.stat().st_size and dst.stat().st_mtime >= src.stat().st_mtime:
            continue
        dst.parent.mkdir(parents=True, exist_ok=True)
        dst.unlink(missing_ok=True)
        if sys.platform == "darwin" and subprocess.run(["cp", "-c", str(src), str(dst)], capture_output=True).returncode == 0:
            continue
        shutil.copy2(src, dst)
    for path in sorted(destination.rglob("*"), reverse=True):
        if path.is_file() and path not in keep:
            path.unlink()
        elif path.is_dir() and not any(path.iterdir()):
            path.rmdir()
    print(f"bundled {len(keep)} model files from {source}")


if __name__ == "__main__":
    main()
