# Web and WebAssembly Face Liveness Detection Sample | Identixia Face SDK

**Face Liveness Detection in the Browser (JavaScript, WebAssembly).** Private, fast, and ready to ship.

![Version](https://img.shields.io/badge/version-2.0.4-0b5fff) ![Platform](https://img.shields.io/badge/platform-Web%20(WebAssembly)-1f2937) ![Type](https://img.shields.io/badge/type-liveness-7c3aed) ![Processing](https://img.shields.io/badge/processing-on--device-059669)

![Identixia Liveness for Web (WebAssembly)](docs/screenshot.jpg)

Identixia Liveness brings face liveness detection and anti-spoofing: passive presentation-attack detection (PAD) on a single selfie and randomized active liveness challenges (turn, look, circle, blink, smile, open mouth), with face detection, head pose, landmarks, and quality checks to guide the user. Everything runs in the user's browser, in WebAssembly on a Web Worker; no image is uploaded: no cloud, no per-call fees, and no
images leaving the device.

## Highlights

- **Face detection**: finds every face in a photo or frame, with bounding box and confidence; up to 50 faces per image.
- **Landmarks and head pose**: facial landmarks, and yaw, pitch, and roll in degrees for pose checks and guidance.
- **Face image quality**: sharpness, lighting, pose, occlusion, and a best-shot score that decides whether a photo is good enough to enroll or match.
- **Facial attributes**: smile, eyes open, glasses, headwear, mask and occlusion, used to guide liveness challenges.
- **Passive liveness (PAD)**: presentation-attack detection on one selfie: printed photos, screen replays, and masks.
- **Active liveness**: randomized challenges (turn, look up or down, circle, blink, smile, open mouth) with a passive check on every frame.
- **One API everywhere**: the same `ix.face/1` requests on servers, desktops, browsers, Android, iOS, Flutter, React Native, Ionic, Capacitor, and .NET MAUI.
- **Fast**: detection in about 19 ms in Chrome, passive liveness in about 0.5 s.
- **Accurate**: passive liveness with 0.4% APCER at 3.6% BPCER on device at threshold 0.5.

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

The web app, the JavaScript SDK with its WebAssembly engines, and the models; 6 face operations; 15 AI models (24.0 MB). The license is not included.

## Documentation

Open **[DOCUMENTATION.html](DOCUMENTATION.html)** for everything about this product: SDK integration with code, the API reference, configuration,
licensing and activation, security, measured performance, deployment, and troubleshooting.

## Licensing

Identixia Liveness is commercial software. To use it in production, get a license for your
domains at [identixia.com](https://identixia.com).

<sub>Identixia Liveness 2.0.4 · JavaScript face SDK, WebAssembly face SDK, browser biometrics, web KYC selfie check · liveness detection · anti-spoofing · biometrics · eKYC</sub>
