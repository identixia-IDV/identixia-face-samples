# Windows, macOS, and Linux Face Recognition and Liveness Detection Sample | Identixia Face SDK

**Face Recognition and Liveness Detection SDK for Windows, macOS, and Linux.** Private, fast, and ready to ship.

![Version](https://img.shields.io/badge/version-2.0.4-0b5fff) ![Platform](https://img.shields.io/badge/platform-Desktop-1f2937) ![Type](https://img.shields.io/badge/type-full-7c3aed) ![Processing](https://img.shields.io/badge/processing-on--device-059669)

![Identixia Face Suite for Desktop](docs/screenshot.jpg)

Identixia Face Suite brings the complete Identixia face biometrics toolkit: face detection, face quality, facial attributes and age, 1:1 face verification, 1:N face identification with galleries, video face tracking that recognizes returning people, and active and passive liveness detection against photo, screen, and mask attacks. Everything runs on the computer, fully offline: no cloud, no per-call fees, and no
images leaving the device.

## Highlights

- **Face detection**: finds every face in a photo or frame, with bounding box and confidence; up to 50 faces per image.
- **Landmarks and head pose**: facial landmarks, and yaw, pitch, and roll in degrees for pose checks and guidance.
- **Face image quality**: sharpness, lighting, pose, occlusion, and a best-shot score that decides whether a photo is good enough to enroll or match.
- **Facial attributes**: smile, eyes open, glasses, headwear, mask and occlusion; age and gender where the license includes demographics.
- **Age estimation**: estimated age in years.
- **1:1 face verification**: compares two faces and returns a similarity score and a pass or fail decision against your threshold.
- **Face templates**: compact, encrypted face templates to store and compare without keeping photos.
- **Video face tracking with re-identification**: follows faces across frames, picks the best shot, and gives a person who leaves and comes back the same person id.
- **One API everywhere**: the same `ix.face/1` requests on servers, desktops, browsers, Android, iOS, Flutter, React Native, Ionic, Capacitor, and .NET MAUI.
- **Fast**: the on-device models, on the computer.
- **Accurate**: 98.2% of genuine pairs accepted at a false match rate of 0.1%, EER 1.20%, 1:N rank-1 98.4%; passive liveness with 0.4% APCER at 3.6% BPCER on device at threshold 0.5.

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

The desktop application for Windows, macOS, and Linux, the native SDK, the Python binding, and samples in 7 languages; 16 face operations; 20 AI models (39.7 MB). The license is not included.

## Documentation

Open **[DOCUMENTATION.html](DOCUMENTATION.html)** for everything about this product: SDK integration with code, the API reference, configuration,
licensing and activation, security, measured performance, deployment, and troubleshooting.

## Licensing

Identixia Face Suite is commercial software. To use it in production, get a license for your
machines at [identixia.com](https://identixia.com).

<sub>Identixia Face Suite 2.0.4 · Windows face SDK, macOS face SDK, Linux face SDK, offline desktop biometrics · face recognition · liveness detection · biometrics · eKYC</sub>
