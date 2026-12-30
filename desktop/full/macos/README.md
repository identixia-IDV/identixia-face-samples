# Identixia Face Suite for macOS

**Native macOS Face Recognition and Liveness Detection App (Swift, SwiftUI).** Private, fast, and ready to ship.

![Version](https://img.shields.io/badge/version-2.0.4-0b5fff) ![Platform](https://img.shields.io/badge/platform-macOS-1f2937) ![Type](https://img.shields.io/badge/type-full-7c3aed) ![Processing](https://img.shields.io/badge/processing-on--device-059669)

![Identixia Face Suite for macOS](docs/screenshot.jpg)

Identixia Face Suite brings the complete Identixia face biometrics toolkit: face detection, face quality, facial attributes and age, 1:1 face verification, 1:N face identification with galleries, video face tracking that recognizes returning people, and active and passive liveness detection against photo, screen, and mask attacks. Everything runs on the Mac, fully offline: no cloud, no per-call fees, and no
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
- **Fast**: the on-device models, on this Mac.
- **Accurate**: 98.2% of genuine pairs accepted at a false match rate of 0.1%, EER 1.20%, 1:N rank-1 98.4%; passive liveness with 0.4% APCER at 3.6% BPCER on device at threshold 0.5.

## Run it in minutes

```sh
open Identixia.xcodeproj        # then press Run
# or
xcodebuild -project Identixia.xcodeproj -scheme Identixia -configuration Release -derivedDataPath build
```

Run `xcodegen generate` after editing `project.yml`. The build copies this type's models from the shared model folder
into the app.

## What you get

The native SwiftUI app and its Xcode project; 16 face operations; 20 AI models (39.7 MB);
and an evaluation license with the `full` tier, bound to this machine.

## Documentation

Open **[DOCUMENTATION.html](DOCUMENTATION.html)** for everything about this product: SDK integration with code, the API reference, configuration,
licensing and activation, security, measured performance, deployment, and troubleshooting.

## Licensing

Identixia Face Suite is commercial software. To use it in production, get a license for your
machines at [identixia.com](https://identixia.com).

<sub>Identixia Face Suite 2.0.4 · Swift face SDK, SwiftUI biometrics, Apple silicon · face recognition · liveness detection · biometrics · eKYC</sub>
