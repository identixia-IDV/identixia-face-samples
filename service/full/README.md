# Server and REST API Face Recognition and Liveness Detection Sample | Identixia Face SDK

**Self-Hosted Face Recognition and Liveness Detection REST API.** Private, fast, and ready to ship.

![Version](https://img.shields.io/badge/version-2.0.4-0b5fff) ![Platform](https://img.shields.io/badge/platform-Self--Hosted%20REST%20API-1f2937) ![Type](https://img.shields.io/badge/type-full-7c3aed) ![Processing](https://img.shields.io/badge/processing-on--premises-059669)

![Identixia Face Suite for Self-Hosted REST API](docs/screenshot.jpg)

Identixia Face Suite brings the complete Identixia face biometrics toolkit: face detection, face quality, facial attributes and age, 1:1 face verification, 1:N face identification with galleries, video face tracking that recognizes returning people, and active and passive liveness detection against photo, screen, and mask attacks. Everything runs on your own servers: Linux, Windows, macOS, or Docker, on premises or in your cloud: no cloud, no per-call fees, and no
images leaving your servers.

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
- **Fast**: detection in about 20 ms on a server CPU.
- **Accurate**: 99.2% of genuine pairs accepted at a false match rate of 0.01%, EER 0.80%, 1:N rank-1 98.9%; passive liveness with 0.3% APCER at 2.1% BPCER on the server at threshold 0.5.
- **Choose your trade-off**: three recognition methods and three detection methods, set in `config.yaml` or per request.

## Before the first run

This repository holds the source. You need a license from [Identixia](https://identixia.com): `license.txt` and `grant.json`.

1. `python3 scripts/fetch_models.py` downloads the models.
2. `python3 scripts/fetch_sdk.py` downloads the SDK library for this computer.
3. Put `license.txt` and `grant.json` next to `config.yaml`. Never commit them.

## Run it in minutes

```sh
python3 -m pip install -r requirements.txt
python3 app.py                  # http://127.0.0.1:9470: the web workspace and POST /execute
python3 app.py --host 0.0.0.0   # serve other machines; every request must send server.token
```

Open http://127.0.0.1:9470 to try every operation in the browser workspace: upload photos or use the camera, see the
results, and check the license on the License page. Then call the API from your backend (below). The same API is also
served by the adapters in `frameworks/`, so you can host it in FastAPI, Express, Spring Boot, ASP.NET Core, Gin, or Laravel.

To run in Docker, mount the host's machine id read-only so the license binding holds: `-v /etc/machine-id:/etc/machine-id:ro`.

## What you get

The REST server and web workspace, the native SDK for Linux, Windows, and macOS, samples in 7 languages, and adapters for 6 web frameworks; 36 face operations; 59 AI models (2.29 GB). The license is not included.

## Documentation

Open **[DOCUMENTATION.html](DOCUMENTATION.html)** for everything about this product: SDK integration with code, the API reference, configuration,
licensing and activation, security, measured performance, deployment, and troubleshooting.

## Licensing

Identixia Face Suite is commercial software. To use it in production, get a license for your
machines at [identixia.com](https://identixia.com).

<sub>Identixia Face Suite 2.0.4 · self-hosted biometrics API, on-premises face API, Docker face recognition server · face recognition · liveness detection · biometrics · eKYC</sub>
