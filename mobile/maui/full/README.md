# .NET MAUI Face Recognition and Liveness Detection Sample | Identixia Face SDK

**.NET MAUI Face Recognition and Liveness Detection SDK for Android and iOS (C#).** Private, fast, and ready to ship.

![Version](https://img.shields.io/badge/version-2.0.4-0b5fff) ![Platform](https://img.shields.io/badge/platform-.NET%20MAUI-1f2937) ![Type](https://img.shields.io/badge/type-full-7c3aed) ![Processing](https://img.shields.io/badge/processing-on--device-059669)

![Identixia Face Suite for .NET MAUI](docs/screenshot.jpg)

Identixia Face Suite brings the complete Identixia face biometrics toolkit: face detection, face quality, facial attributes and age, 1:1 face verification, 1:N face identification with galleries, video face tracking that recognizes returning people, and active and passive liveness detection against photo, screen, and mask attacks. Everything runs on the phone, fully offline: no cloud, no per-call fees, and no
images leaving the device.

## Highlights

- **Face detection**: finds every face in a photo or frame, with bounding box and confidence; up to 50 faces per image.
- **Landmarks and head pose**: facial landmarks, and yaw, pitch, and roll in degrees for pose checks and guidance.
- **Face image quality**: sharpness, lighting, pose, occlusion, and a best-shot score that decides whether a photo is good enough to enroll or match.
- **Facial attributes**: smile, eyes open, glasses, headwear, mask and occlusion; age and gender where the license includes demographics.
- **Age estimation**: estimated age in years.
- **1:1 face verification**: compares two faces and returns a similarity score and a pass or fail decision against your threshold.
- **Face templates**: compact, encrypted face templates to store and compare without keeping photos.
- **1:N face identification**: galleries of enrolled people: enroll, list, remove, and search a face for the best candidates.
- **One API everywhere**: the same `ix.face/1` requests on servers, desktops, browsers, Android, iOS, Flutter, React Native, Ionic, Capacitor, and .NET MAUI.
- **Fast**: detection in about 11 ms on an iPhone 15; a face match in about 30 ms on an iPhone 15.
- **Accurate**: 98.2% of genuine pairs accepted at a false match rate of 0.1%, EER 1.20%, 1:N rank-1 98.4%; passive liveness with 0.4% APCER at 3.6% BPCER on device at threshold 0.5.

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

The .NET MAUI app and its native SDK bridge for Android and iOS; 23 face operations; 20 AI models (39.7 MB). The license is not included.

## Documentation

Open **[DOCUMENTATION.html](DOCUMENTATION.html)** for everything about this product: SDK integration with code, the API reference, configuration,
licensing and activation, security, measured performance, deployment, and troubleshooting.

## Licensing

Identixia Face Suite is commercial software. To use it in production, get a license for your
app ids at [identixia.com](https://identixia.com).

<sub>Identixia Face Suite 2.0.4 · .NET MAUI, C# face SDK, Xamarin alternative · face recognition · liveness detection · biometrics · eKYC</sub>
