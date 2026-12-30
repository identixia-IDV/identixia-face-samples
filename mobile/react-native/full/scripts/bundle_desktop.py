"""Copy the desktop runtime into a built macOS, Windows, or Linux React Native app.

    python3 scripts/bundle_desktop.py <destination> [macos|windows|linux]
"""
import shutil
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parents[1]


def main() -> None:
    destination = Path(sys.argv[1])
    platform = sys.argv[2] if len(sys.argv) > 2 else "macos"
    source = HERE / "desktop" / platform
    if not (source / "models" / "catalog.ixm").is_file():
        sys.exit(f"{source} has no Identixia desktop models")
    if destination.exists():
        shutil.rmtree(destination)
    shutil.copytree(source, destination)
    print(f"bundled desktop/{platform} into {destination}")


if __name__ == "__main__":
    main()
