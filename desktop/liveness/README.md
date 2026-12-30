# Windows, macOS, and Linux Face Liveness Detection Sample | Identixia Face SDK

**Face Liveness Detection SDK for Windows, macOS, and Linux.** Private, fast, and ready to ship.

![Version](https://img.shields.io/badge/version-2.0.4-0b5fff) ![Platform](https://img.shields.io/badge/platform-Desktop-1f2937) ![Type](https://img.shields.io/badge/type-liveness-7c3aed) ![Processing](https://img.shields.io/badge/processing-on--device-059669)

![Identixia Liveness for Desktop](docs/screenshot.jpg)

Identixia Liveness brings face liveness detection and anti-spoofing: passive presentation-attack detection (PAD) on a single selfie and randomized active liveness challenges (turn, look, circle, blink, smile, open mouth), with face detection, head pose, landmarks, and quality checks to guide the user. Everything runs on the computer, fully offline: no cloud, no per-call fees, and no
images leaving the device.

## Highlights

- **Face detection**: finds every face in a photo or frame, with bounding box and confidence; up to 50 faces per image.
- **Landmarks and head pose**: facial landmarks, and yaw, pitch, and roll in degrees for pose checks and guidance.
- **Face image quality**: sharpness, lighting, pose, occlusion, and a best-shot score that decides whether a photo is good enough to enroll or match.
- **Facial attributes**: smile, eyes open, glasses, headwear, mask and occlusion, used to guide liveness challenges.
- **Passive liveness (PAD)**: presentation-attack detection on one selfie: printed photos, screen replays, and masks.
- **Active liveness**: randomized challenges (turn, look up or down, circle, blink, smile, open mouth) with a passive check on every frame.
- **One API everywhere**: the same `ix.face/1` requests on servers, desktops, browsers, Android, iOS, Flutter, React Native, Ionic, Capacitor, and .NET MAUI.
- **Fast**: the on-device models, on the computer.
- **Accurate**: passive liveness with 0.4% APCER at 3.6% BPCER on device at threshold 0.5.

## Before the first run

This repository holds the source. You need a license from [Identixia](https://identixia.com): `license.txt` and `grant.json`.

1. `python3 scripts/fetch_models.py` downloads the models.
2. `python3 scripts/fetch_sdk.py` downloads the SDK library for this computer.
3. Put `license.txt` and `grant.json` next to `config.yaml`. For the native Mac app put both in `macos/` too, and run
   `python3 macos/scripts/fetch_models.py`. Never commit them.
4. On Windows and Linux start `python3 app.py`; the ready-made applications in `bin/` are not in this repository.

## Run it in minutes

Double-click the launcher for your system:

| System | Launcher |
|---|---|
| macOS | `Identixia.command` |
| Windows | `Identixia.bat` |
| Linux | `Identixia.sh` |

On macOS open `Identixia.app`, the native SwiftUI application. On Windows open `Identixia.exe` in `bin/windows-x64` or
`bin/windows-arm64`. On Linux open `Identixia` in `bin/linux-x86_64` or `bin/linux-aarch64`. The launchers do the same.
The application loads the models and runs every request in its own process.
```sh
python3 -m pip install -r requirements.txt
python3 app.py
```

starts the same workspace from this folder when a native window is not available.

## What you get

The desktop application for Windows, macOS, and Linux, the native SDK, the Python binding, and samples in 7 languages; 6 face operations; 15 AI models (24.0 MB). The license is not included.

## Documentation

Open **[DOCUMENTATION.html](DOCUMENTATION.html)** for everything about this product: SDK integration with code, the API reference, configuration,
licensing and activation, security, measured performance, deployment, and troubleshooting.

## Licensing

Identixia Liveness is commercial software. To use it in production, get a license for your
machines at [identixia.com](https://identixia.com).

<sub>Identixia Liveness 2.0.4 · Windows face SDK, macOS face SDK, Linux face SDK, offline desktop biometrics · liveness detection · anti-spoofing · biometrics · eKYC</sub>
