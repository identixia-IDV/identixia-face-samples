# Face Recognition and Liveness Detection Sample Apps | Identixia Face SDK

Complete apps for Identixia FaceSDK 2.0.4: the web service, desktop apps, the browser app, and mobile apps for Android, iOS, Flutter,
React Native, Capacitor, Ionic, and .NET MAUI. Each comes as `full`, `liveness`, and `recognition`; the service as `full`.

## Choose a download path

| Path | What you get | What to do next |
| --- | --- | --- |
| [Project ZIPs](https://github.com/identixia-IDV/identixia-face-samples/releases/tag/v2.0.4) | Project source, Identixia SDK artifacts, and models | Extract the ZIP. For the server, extract its companion model ZIPs into the same parent folder. Follow the bundled README for licensing and any build tools or third-party dependencies. |
| Git clone | Project source, configuration, and setup scripts | Choose a project below. Run `python3 scripts/fetch_models.py` inside it. Server and desktop projects also use `python3 scripts/fetch_sdk.py`. Other projects install their pinned SDK through npm, GitHub Packages Maven, Swift Package Manager, the Flutter Git tag, or NuGet. |

The models and native runtimes come from [Cloudflare R2](https://downloads.identixia.com/facesdk/2.0.4/FILES.json). The R2 manifest also lists individual SDK binaries and bindings. Use the registry or Git tag in the project README for managed packages.

**You need a license from [Identixia](https://identixia.com): `license.txt` and `grant.json`, bound to your computer, app id, or domain.**
Neither download includes credentials. If Identixia sends a `catalog.ixm` with your license, put it in `models/` before fetching models.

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

1. Choose the sample by platform and edition. Use the source checkout or download its project ZIP from the [versioned release](https://github.com/identixia-IDV/identixia-face-samples/releases/tag/v2.0.4).
2. Follow the README for your distribution. Source checkouts fetch models and SDK packages. The ZIPs include the Identixia packages and models, with two companion model ZIPs for the server.
3. [Request your license and grant](https://docs.identixia.com/guides/request-a-license-and-support) and place both files as instructed for your platform.
4. Run the app and confirm its license is active before deploying it.

See the [Face SDK integration guide](https://docs.identixia.com/face-sdk/integration-guide) and [versioned API reference](https://downloads.identixia.com/facesdk/2.0.4/docs/README.md).

For license requests, file placement, and recovery, see [Get a license, grant, packages, and models](docs/setup/downloads.md).
