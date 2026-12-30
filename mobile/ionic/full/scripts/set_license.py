"""Put your license into the app page of a React Native, Capacitor, Ionic, or .NET MAUI product.

    python3 scripts/set_license.py --grant grant.json --android license-android.txt --ios license-ios.txt

The keys are bound to your application id and bundle id. Do not commit the changed page to a public repository.
"""
import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PAGES = ("src/workspace.ts", "www/index.html", "Resources/Raw/wwwroot/index.html")
MARK = "window.ixRuntime = "


def replace(html: str, grant, licenses: dict) -> str:
    start = html.index(MARK) + len(MARK)
    runtime, length = json.JSONDecoder().raw_decode(html[start:])
    runtime["grant"] = grant
    runtime["licenses"] = licenses
    return html[:start] + json.dumps(runtime) + html[start + length:]


def rewrite(path: Path, grant, licenses: dict) -> None:
    text = path.read_text(encoding="utf-8")
    if path.suffix == ".ts":  # the page is one JSON string
        lead = "export default "
        start = text.index(lead) + len(lead)
        html, length = json.JSONDecoder().raw_decode(text[start:])
        text = text[:start] + json.dumps(replace(html, grant, licenses)) + text[start + length:]
    else:
        text = replace(text, grant, licenses)
    path.write_text(text, encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--grant", type=Path, required=True)
    parser.add_argument("--android", type=Path)
    parser.add_argument("--ios", type=Path)
    args = parser.parse_args()
    licenses = {name: path.read_text().strip() for name, path in (("android", args.android), ("ios", args.ios)) if path}
    if not licenses:
        parser.error("give --android, --ios, or both")
    page = next(ROOT / name for name in PAGES if (ROOT / name).is_file())
    rewrite(page, json.loads(args.grant.read_text()), licenses)
    print(f"wrote the license into {page.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
