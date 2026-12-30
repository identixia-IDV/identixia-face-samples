# .NET MAUI Face Liveness Detection Sample | Identixia Face SDK

**.NET MAUI Face Liveness Detection SDK for Android and iOS (C#).** Private, fast, and ready to ship.

![Version](https://img.shields.io/badge/version-2.0.4-0b5fff) ![Platform](https://img.shields.io/badge/platform-.NET%20MAUI-1f2937) ![Type](https://img.shields.io/badge/type-liveness-7c3aed) ![Processing](https://img.shields.io/badge/processing-on--device-059669)

![Identixia Liveness for .NET MAUI](docs/screenshot.jpg)

Identixia Liveness brings face liveness detection and anti-spoofing: passive presentation-attack detection (PAD) on a single selfie and randomized active liveness challenges (turn, look, circle, blink, smile, open mouth), with face detection, head pose, landmarks, and quality checks to guide the user. Everything runs on the phone, fully offline: no cloud, no per-call fees, and no
images leaving the device.

## Highlights

- **Face detection**: finds every face in a photo or frame, with bounding box and confidence; up to 50 faces per image.
- **Landmarks and head pose**: facial landmarks, and yaw, pitch, and roll in degrees for pose checks and guidance.
- **Face image quality**: sharpness, lighting, pose, occlusion, and a best-shot score that decides whether a photo is good enough to enroll or match.
- **Facial attributes**: smile, eyes open, glasses, headwear, mask and occlusion, used to guide liveness challenges.
- **Passive liveness (PAD)**: presentation-attack detection on one selfie: printed photos, screen replays, and masks.
- **Active liveness**: randomized challenges (turn, look up or down, circle, blink, smile, open mouth) with a passive check on every frame.
- **One API everywhere**: the same `ix.face/1` requests on servers, desktops, browsers, Android, iOS, Flutter, React Native, Ionic, Capacitor, and .NET MAUI.
- **Fast**: detection in about 11 ms on an iPhone 15, passive liveness in about 0.1 s.
- **Accurate**: passive liveness with 0.4% APCER at 3.6% BPCER on device at threshold 0.5.

## Before the first run

This repository holds the source. You need a license from [Identixia](https://identixia.com): `license.txt` and `grant.json`.

1. `python3 scripts/fetch_models.py` downloads the models.
2. `python3 scripts/fetch_sdk.py` downloads the SDK library for this computer; only the desktop app needs it.
3. Run `python3 scripts/set_license.py --grant grant.json --android license-android.txt --ios license-ios.txt`. For a desktop app
   put `license.txt` and `grant.json` in `desktop/<macos|windows|linux>/`. Never commit them.
4. Change the application id and bundle id to the ones on your license, and set your own signing team.

## Run it in minutes

```sh
dotnet workload install maui   # once
dotnet build -t:Run -f net10.0-android
dotnet build -t:Run -f net10.0-ios -p:RuntimeIdentifier=ios-arm64
dotnet build -t:Run -f net10.0-windows10.0.19041.0
```

Windows needs the .NET 10 SDK and runtime. If `dotnet --list-runtimes` does not show `Microsoft.NETCore.App 10`, install .NET 10 or set `DOTNET_ROOT` to that install before launching the built `.exe`.

## What you get

The .NET MAUI app and its native SDK bridge for Android and iOS; 6 face operations; 15 AI models (24.0 MB). The license is not included.

## Documentation

Open **[DOCUMENTATION.html](DOCUMENTATION.html)** for everything about this product: SDK integration with code, the API reference, configuration,
licensing and activation, security, measured performance, deployment, and troubleshooting.

## Licensing

Identixia Liveness is commercial software. To use it in production, get a license for your
app ids at [identixia.com](https://identixia.com).

<sub>Identixia Liveness 2.0.4 · .NET MAUI, C# face SDK, Xamarin alternative · liveness detection · anti-spoofing · biometrics · eKYC</sub>
