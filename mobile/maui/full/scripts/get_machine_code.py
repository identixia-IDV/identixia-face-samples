"""Show the FaceSDK license binding for this sample without activating it."""
import argparse
import ctypes
import os
from pathlib import Path
import platform
import re
import sys

ROOT = Path(__file__).resolve().parent.parent
NATIVE = {"desktop", "service", "macos"}
HYBRID = {"flutter", "react-native", "capacitor", "ionic", "maui"}


def setting(config, key):
    match = re.search(r"^[ \t]*" + key + r":[ \t]*([^#\r\n]+)", config, re.M)
    if not match:
        raise ValueError(f"Missing {key} in config.yaml")
    return match.group(1).strip().strip("'\"")


def runtime(folder):
    cpu = platform.machine().lower()
    if cpu not in {"arm64", "aarch64", "x86_64", "amd64", "x64"} or ctypes.sizeof(ctypes.c_void_p) != 8:
        raise ValueError("Use 64-bit Python for x64 or ARM64.")
    arm = cpu in {"arm64", "aarch64"}
    if sys.platform == "win32":
        system, arch, filename = "windows", "arm64" if arm else "x64", "identixia_face.dll"
    elif sys.platform == "darwin":
        system, arch, filename = "macos", "arm64" if arm else "x86_64", "libidentixia_face.dylib"
    elif sys.platform == "linux":
        system, arch, filename = "linux", "aarch64" if arm else "x86_64", "libidentixia_face.so"
    else:
        raise ValueError("Run this on the target Windows, macOS or Linux host.")
    target = f"{system}-{arch}"
    candidates = [folder / "sdk/lib" / target, folder / system / "sdk",
                  folder / "desktop" / system / "lib"]
    for directory in candidates:
        if (directory / filename).is_file():
            return directory / filename, folder / "sdk/deps" / target
    raise ValueError(f"Missing {filename} for {target}.")


def machine_code(library, deps):
    from contextlib import ExitStack
    with ExitStack() as stack:
        if sys.platform == "win32":
            for directory in [library.parent, deps]:
                if directory.is_dir():
                    stack.enter_context(os.add_dll_directory(str(directory)))
        if sys.platform == "linux" and deps.is_dir():
            for dependency in sorted(deps.glob("libonnxruntime.so*")):
                ctypes.CDLL(str(dependency))
        sdk = ctypes.CDLL(str(library))
        fn = sdk.ix_face_machine_code
        fn.argtypes = [ctypes.POINTER(ctypes.c_char), ctypes.c_size_t]
        fn.restype = ctypes.c_int
        buffer = ctypes.create_string_buffer(4096)
        status = fn(buffer, len(buffer))
        if status:
            raise ValueError(f"SDK returned {status}. Check access to the host machine ID.")
        code = buffer.value.decode("ascii")
        if not code.startswith("IXMC2.") or len(code) <= 6 or any(c.isspace() for c in code):
            raise ValueError("The SDK did not return a valid IXMC2 machine code.")
        return code


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--desktop", action="store_true", help="Get a machine code for a hybrid desktop build.")
    args = parser.parse_args()
    config = ROOT / "config.yaml"
    if not config.exists():
        config = ROOT / "assets/config.yaml"
    text = config.read_text(encoding="utf-8-sig")
    kind = setting(text, "platform")
    if args.desktop and kind not in HYBRID | NATIVE:
        parser.error("This sample does not use a desktop machine code.")
    if kind in NATIVE or args.desktop:
        if kind == "macos" and sys.platform != "darwin":
            raise ValueError("Run this helper on the Mac that will run the sample.")
        folder = ROOT.parent if kind == "macos" else ROOT
        try:
            library, deps = runtime(folder)
            print(machine_code(library, deps))
        except (ValueError, OSError, AttributeError) as exc:
            restore = ("Run python3 scripts/fetch_sdk.py from " + str(folder)
                       if (folder / "scripts/fetch_sdk.py").exists() else
                       "Restore the matching native SDK and dependencies from the project ZIP")
            raise ValueError(f"{exc} {restore} and retry.") from exc
    elif kind == "wasm":
        print("Browser licenses use hostnames. No machine code is required.")
        print("Configured domains:", setting(text, "domains").strip("[]"))
        print("Request the actual hostname used in your browser, including localhost for local testing.")
    elif kind in HYBRID | {"android", "ios"}:
        print("Mobile licenses use app identifiers. No machine code is required.")
        print("Configured sample ID:", setting(text, "bundleId"))
        print("Confirm the final Android applicationId or iOS bundle ID, including any build suffix.")
        if kind in HYBRID:
            print("For a desktop build, run this helper on the target computer with --desktop.")
    else:
        raise ValueError(f"Unrecognized platform: {kind}")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError) as error:
        sys.exit(f"License identifier unavailable: {error}")
