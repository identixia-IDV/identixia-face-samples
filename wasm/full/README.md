# Web and WebAssembly Face Recognition and Liveness Detection Sample | Identixia Face SDK

**Face Recognition and Liveness Detection in the Browser (JavaScript, WebAssembly).** Private, fast, and ready to ship.

![Version](https://img.shields.io/badge/version-2.0.4-0b5fff) ![Platform](https://img.shields.io/badge/platform-Web%20(WebAssembly)-1f2937) ![Type](https://img.shields.io/badge/type-full-7c3aed) ![Processing](https://img.shields.io/badge/processing-on--device-059669)

![Identixia Face Suite for Web (WebAssembly)](docs/screenshot.jpg)

Identixia Face Suite brings the complete Identixia face biometrics toolkit: face detection, face quality, facial attributes and age, 1:1 face verification, 1:N face identification with galleries, video face tracking that recognizes returning people, and active and passive liveness detection against photo, screen, and mask attacks. Everything runs in the user's browser, in WebAssembly on a Web Worker; no image is uploaded: no cloud, no per-call fees, and no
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
- **Fast**: detection in about 19 ms in Chrome.
- **Accurate**: 98.2% of genuine pairs accepted at a false match rate of 0.1%, EER 1.20%, 1:N rank-1 98.4%; passive liveness with 0.4% APCER at 3.6% BPCER on device at threshold 0.5.

## Before the first run

This repository holds the source. You need a license from [Identixia](https://identixia.com): `license.txt` and `grant.json`.

1. `python3 scripts/fetch_models.py` downloads the models.
2. `npm install` installs the browser SDK.
3. Put `license.txt` and `grant.json` next to `config.yaml`. Never commit them.

## Run it in minutes

```sh
python3 serve.py                # http://localhost:9473
```

Open http://localhost:9473 in a supported browser. Allow the camera to try live tracking and liveness, or drop in photos.
`?variant=scalar` (or `simd`, `simd-mt`, `mt`) forces an engine build. To publish, copy this folder to any static host:
see [Going to production](#going-to-production).

## What you get

The web app, the JavaScript SDK with its WebAssembly engines, and the models; 23 face operations; 20 AI models (39.7 MB). The license is not included.

## Documentation

Open **[DOCUMENTATION.html](DOCUMENTATION.html)** for everything about this product: SDK integration with code, the API reference, configuration,
licensing and activation, security, measured performance, deployment, and troubleshooting.

## Licensing

Identixia Face Suite is commercial software. To use it in production, get a license for your
domains at [identixia.com](https://identixia.com).

<sub>Identixia Face Suite 2.0.4 · JavaScript face SDK, WebAssembly face SDK, browser biometrics, web KYC selfie check · face recognition · liveness detection · biometrics · eKYC</sub>
