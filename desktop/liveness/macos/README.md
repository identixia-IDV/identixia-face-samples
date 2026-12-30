# Identixia Liveness for macOS

**Native macOS Face Liveness Detection App (Swift, SwiftUI).** Private, fast, and ready to ship.

![Version](https://img.shields.io/badge/version-2.0.4-0b5fff) ![Platform](https://img.shields.io/badge/platform-macOS-1f2937) ![Type](https://img.shields.io/badge/type-liveness-7c3aed) ![Processing](https://img.shields.io/badge/processing-on--device-059669)

![Identixia Liveness for macOS](docs/screenshot.jpg)

Identixia Liveness brings face liveness detection and anti-spoofing: passive presentation-attack detection (PAD) on a single selfie and randomized active liveness challenges (turn, look, circle, blink, smile, open mouth), with face detection, head pose, landmarks, and quality checks to guide the user. Everything runs on the Mac, fully offline: no cloud, no per-call fees, and no
images leaving the device.

## Highlights

- **Face detection**: finds every face in a photo or frame, with bounding box and confidence; up to 50 faces per image.
- **Landmarks and head pose**: facial landmarks, and yaw, pitch, and roll in degrees for pose checks and guidance.
- **Face image quality**: sharpness, lighting, pose, occlusion, and a best-shot score that decides whether a photo is good enough to enroll or match.
- **Facial attributes**: smile, eyes open, glasses, headwear, mask and occlusion, used to guide liveness challenges.
- **Passive liveness (PAD)**: presentation-attack detection on one selfie: printed photos, screen replays, and masks.
- **Active liveness**: randomized challenges (turn, look up or down, circle, blink, smile, open mouth) with a passive check on every frame.
- **One API everywhere**: the same `ix.face/1` requests on servers, desktops, browsers, Android, iOS, Flutter, React Native, Ionic, Capacitor, and .NET MAUI.
- **Fast**: the on-device models, on this Mac.
- **Accurate**: passive liveness with 0.4% APCER at 3.6% BPCER on device at threshold 0.5.

## Run it in minutes

```sh
open Identixia.xcodeproj        # then press Run
# or
xcodebuild -project Identixia.xcodeproj -scheme Identixia -configuration Release -derivedDataPath build
```

Run `xcodegen generate` after editing `project.yml`. The build copies this type's models from the shared model folder
into the app.

## What you get

The native SwiftUI app and its Xcode project; 6 face operations; 15 AI models (24.0 MB);
and an evaluation license with the `liveness` tier, bound to this machine.

## Documentation

Open **[DOCUMENTATION.html](DOCUMENTATION.html)** for everything about this product: SDK integration with code, the API reference, configuration,
licensing and activation, security, measured performance, deployment, and troubleshooting.

## Licensing

Identixia Liveness is commercial software. To use it in production, get a license for your
machines at [identixia.com](https://identixia.com).

<sub>Identixia Liveness 2.0.4 · Swift face SDK, SwiftUI biometrics, Apple silicon · liveness detection · anti-spoofing · biometrics · eKYC</sub>
