# Face Recognition and Liveness Detection Sample Apps | Identixia Face SDK

Complete apps for Identixia FaceSDK 2.0.4: the web service, desktop apps, the browser app, and mobile apps for Android, iOS, Flutter,
React Native, Capacitor, Ionic, and .NET MAUI. Each comes as `full`, `liveness`, and `recognition`; the service as `full`.

The SDK comes from the public packages. Models and server or desktop libraries come from `https://downloads.identixia.com/facesdk/2.0.4/`.
**You need a license from [Identixia](https://identixia.com): `license.txt` and `grant.json`, bound to your computer, app id, or domain.**
None is included. If Identixia sends a `catalog.ixm` with your license, put it in `models/` before step 1.

## Find a sample by platform

| Platform | Sample editions |
| --- | --- |
| Server and REST API | [Full](service/full/README.md) |
| Desktop | [Full](desktop/full/README.md) · [Recognition](desktop/recognition/README.md) · [Liveness](desktop/liveness/README.md) |
| WebAssembly | [Full](wasm/full/README.md) · [Recognition](wasm/recognition/README.md) · [Liveness](wasm/liveness/README.md) |
| Android | [Full](mobile/android/full/README.md) · [Recognition](mobile/android/recognition/README.md) · [Liveness](mobile/android/liveness/README.md) |
| iOS | [Full](mobile/ios/full/README.md) · [Recognition](mobile/ios/recognition/README.md) · [Liveness](mobile/ios/liveness/README.md) |
| Flutter | [Full](mobile/flutter/full/README.md) · [Recognition](mobile/flutter/recognition/README.md) · [Liveness](mobile/flutter/liveness/README.md) |
| React Native | [Full](mobile/react-native/full/README.md) · [Recognition](mobile/react-native/recognition/README.md) · [Liveness](mobile/react-native/liveness/README.md) |
| Capacitor | [Full](mobile/capacitor/full/README.md) · [Recognition](mobile/capacitor/recognition/README.md) · [Liveness](mobile/capacitor/liveness/README.md) |
| Ionic | [Full](mobile/ionic/full/README.md) · [Recognition](mobile/ionic/recognition/README.md) · [Liveness](mobile/ionic/liveness/README.md) |
| .NET MAUI | [Full](mobile/maui/full/README.md) · [Recognition](mobile/maui/recognition/README.md) · [Liveness](mobile/maui/liveness/README.md) |

See [release downloads](https://github.com/identixia-IDV/identixia-face-samples/releases) for project bundles with models and SDK packages.

## Start

In the product's folder:

1. `python3 scripts/fetch_models.py` downloads the models.
2. `python3 scripts/fetch_sdk.py`, where the script exists, downloads the library for the service or a desktop app.
3. Add your license:
   - Service, desktop, browser, Android, iOS: put `license.txt` and `grant.json` next to `config.yaml`.
   - Flutter: `assets/runtime/grant.json` and `assets/runtime/<android|ios>/license.txt`; for a desktop app both files in `assets/runtime/<system>/`.
   - React Native, Capacitor, Ionic, .NET MAUI: `python3 scripts/set_license.py --grant grant.json --android ... --ios ...`; for a desktop app
     both files in `desktop/<system>/`.
4. Follow the product's own README to build and run it.

Change the application id or bundle id to the one your license names. Set your own signing team in Xcode.

- **Android** resolves the SDK from GitHub Packages: set `IDENTIXIA_MAVEN_USER` and `IDENTIXIA_MAVEN_TOKEN` (scope `read:packages`).
- **Browser**: run `npm install` once.
- **Service on Laravel**: `cp .env.example .env && php artisan key:generate`.

Never commit your license, grant, or access token.
