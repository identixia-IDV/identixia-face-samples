# Flutter Face Recognition and Liveness Detection Sample | Identixia Face SDK

**Flutter Face Recognition and Liveness Detection SDK for Android and iOS.** Private, fast, and ready to ship.

![Version](https://img.shields.io/badge/version-2.0.4-0b5fff) ![Platform](https://img.shields.io/badge/platform-Flutter-1f2937) ![Type](https://img.shields.io/badge/type-full-7c3aed) ![Processing](https://img.shields.io/badge/processing-on--device-059669)

![Identixia Face Suite for Flutter](docs/screenshot.jpg)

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
- **Video face tracking with re-identification**: follows faces across frames, picks the best shot, and gives a person who leaves and comes back the same person id.
- **One API everywhere**: the same `ix.face/1` requests on servers, desktops, browsers, Android, iOS, Flutter, React Native, Ionic, Capacitor, and .NET MAUI.
- **Fast**: detection in about 11 ms on an iPhone 15; a face match in about 30 ms on an iPhone 15.
- **Accurate**: 98.2% of genuine pairs accepted at a false match rate of 0.1%, EER 1.20%, 1:N rank-1 98.4%; passive liveness with 0.4% APCER at 3.6% BPCER on device at threshold 0.5.

## Before the first run

This repository holds the source. You need a license from [Identixia](https://identixia.com): `license.txt` and `grant.json`.

1. `python3 scripts/fetch_models.py` downloads the models.
2. `python3 scripts/fetch_sdk.py` downloads the SDK library for this computer; only the desktop app needs it.
3. Put `grant.json` in `assets/runtime/` and `license.txt` in `assets/runtime/android/` and `assets/runtime/ios/`. For a desktop app
   put both files in `assets/runtime/<macos|windows|linux>/`. Never commit them.
4. Change the application id and bundle id to the ones on your license, and set your own signing team.

## Run it in minutes

```sh
flutter pub get
flutter run                     # on a connected Android phone or iPhone
flutter build apk --release     # or: flutter build ipa
```

## What you get

The Flutter app and the `identixia_facesdk` plugin for Android and iOS; 16 face operations; 20 AI models (39.7 MB). The license is not included.

## Documentation

Open **[DOCUMENTATION.html](DOCUMENTATION.html)** for everything about this product: SDK integration with code, the API reference, configuration,
licensing and activation, security, measured performance, deployment, and troubleshooting.

## Licensing

Identixia Face Suite is commercial software. To use it in production, get a license for your
app ids at [identixia.com](https://identixia.com).

<sub>Identixia Face Suite 2.0.4 · Dart face SDK, Flutter plugin, cross-platform biometrics · face recognition · liveness detection · biometrics · eKYC</sub>
