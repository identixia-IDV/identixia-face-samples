# Face recognition and liveness detection samples

**Identixia FaceSDK 2.0.4** · [Request an evaluation license](https://docs.identixia.com/document-sdk-samples-and-support/request-a-license-and-support) · [Documentation](https://docs.identixia.com/facesdk/face-sdk) · [Support](https://docs.identixia.com/document-sdk-samples-and-support/contact-us)

Try face verification, passive selfie checks and active camera challenges with a working sample before you integrate the SDK.

Use the current 2.0.4 revision 5 downloads for Windows startup fixes. Keep the desktop terminal open while using an external browser. Press Ctrl+C to stop it.

**Run the Full REST API in Docker with bundled models** — [Setup and command reference](service/full/DOCKER.md) · [Docker Hub](https://hub.docker.com/r/identixia/face-sdk)

## Try the Face SDK API

[Open the interactive reference](tools/face-api/README.md) to compare request bodies, responses and native function calls. Run the explorer locally to test Server Full with your own images.

## Get your license identifier

From a sample folder, run `python3 scripts/get_machine_code.py` (Windows: `py -3 scripts/get_machine_code.py`). Desktop and server samples use the native SDK to print an `IXMC2.` code without loading models. Send it privately to Identixia. Mobile and browser samples show the configured app ID or hostnames. For hybrid desktop builds, add `--desktop`.

## Where should I start?

| Goal | Open this sample | First result |
| --- | --- | --- |
| Try the UI in a browser | [WebAssembly Full](wasm/full/README.md) | Detect a face in a photo, then try a live challenge. |
| Test a backend | [Python REST API](service/full/README.md) | Send a verification request and compare the verdict with the workspace. |
| Compare two faces on a phone | [Android Recognition](mobile/android/recognition/README.md) or [iOS Recognition](mobile/ios/recognition/README.md) | Compare two photos of one person, then change the second person. |
| Test a camera for presentation attacks | [Flutter Liveness](mobile/flutter/liveness/README.md) | Compare a live selfie with a printed portrait. |

**Download a sample** from the [2.0.4 release](https://github.com/identixia-IDV/identixia-face-samples/releases/tag/v2.0.4). Choose the ZIP for your platform and edition. Native macOS projects are included in Desktop. The server also requires both companion model archives. Follow the [download guide](docs/setup/downloads.md) to verify checksums.

**Or clone the source** and open the README for the project you want to run. The project guide shows how to fetch the matching models and dependencies.


```sh
git clone https://github.com/identixia-IDV/identixia-face-samples.git
cd identixia-face-samples
```

Both distributions need an issued license and matching grant. For a browser trial, request `localhost`. For a mobile app, give the application ID or bundle ID. For a desktop or service, request a license for the target machine.

## Choose a platform and edition

**Full** combines recognition and liveness. **Recognition** compares faces and supports tracking. **Liveness** checks a live capture. The server ships as Full, with operations controlled by the license.

| Platform | Full | Recognition | Liveness |
| --- | --- | --- | --- |
| Python REST API | [Full](service/full/README.md) | — | — |
| Windows, Linux and macOS | [Full](desktop/full/README.md) | [Recognition](desktop/recognition/README.md) | [Liveness](desktop/liveness/README.md) |
| Native macOS | [Full](desktop/full/macos/README.md) | [Recognition](desktop/recognition/macos/README.md) | [Liveness](desktop/liveness/macos/README.md) |
| WebAssembly | [Full](wasm/full/README.md) | [Recognition](wasm/recognition/README.md) | [Liveness](wasm/liveness/README.md) |
| Android | [Full](mobile/android/full/README.md) | [Recognition](mobile/android/recognition/README.md) | [Liveness](mobile/android/liveness/README.md) |
| iOS | [Full](mobile/ios/full/README.md) | [Recognition](mobile/ios/recognition/README.md) | [Liveness](mobile/ios/liveness/README.md) |
| Flutter | [Full](mobile/flutter/full/README.md) | [Recognition](mobile/flutter/recognition/README.md) | [Liveness](mobile/flutter/liveness/README.md) |
| React Native | [Full](mobile/react-native/full/README.md) | [Recognition](mobile/react-native/recognition/README.md) | [Liveness](mobile/react-native/liveness/README.md) |
| Capacitor | [Full](mobile/capacitor/full/README.md) | [Recognition](mobile/capacitor/recognition/README.md) | [Liveness](mobile/capacitor/liveness/README.md) |
| Ionic | [Full](mobile/ionic/full/README.md) | [Recognition](mobile/ionic/recognition/README.md) | [Liveness](mobile/ionic/liveness/README.md) |
| .NET MAUI | [Full](mobile/maui/full/README.md) | [Recognition](mobile/maui/recognition/README.md) | [Liveness](mobile/maui/liveness/README.md) |

## Check your results

Start with one clear portrait and a blank frame. Then use the test table in the project README. Keep the device and threshold fixed when comparing two runs.

[Evaluation worksheet](docs/evaluation.md) · [API examples](https://docs.identixia.com/facesdk/api/index) · [Production deployment](https://docs.identixia.com/facesdk/deployment)

![Face detection controls in the FaceSDK browser sample](wasm/full/docs/screenshot.jpg)
