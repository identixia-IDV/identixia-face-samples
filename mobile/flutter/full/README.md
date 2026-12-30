# Flutter Face Recognition and Liveness Detection Sample | Identixia Face SDK

Identixia Face SDK 2.0.4 sample for Flutter, Full edition.

![Identixia Face SDK sample workspace](docs/screenshot.jpg)

Download the SDK and model bundle from [GitHub Releases](https://github.com/identixia-IDV/identixia-face-samples/releases/tag/v2.0.4).

## Quick start

**Requirements.** A current Flutter toolchain with Dart 3.6 or newer, JDK 17 and Android SDK 35 for Android, and Xcode and CocoaPods for iOS.



If support issued a catalog with your grant, place it at `models/catalog.ixm` first.

From this project folder, run `python3 scripts/fetch_models.py` to download the models.

The project's `pubspec.yaml` pins the published Flutter plugin, including the 2.0.4 manifest fix.

Complete the [Licensing](#licensing) steps before running the project.



```sh
flutter pub get
flutter run
```

For a supported desktop target, the project README and SDK integration guide describe the platform-specific build.

## Licensing

[Request a license and grant](https://docs.identixia.com/guides/request-a-license-and-support) for the full edition and the Android application ID or iOS bundle ID. Set your own application or bundle ID and signing team before building.
The public downloads contain no customer or evaluation credentials. Keep the files out of source control.

Place the grant at `assets/runtime/grant.json` and the license for your target at `assets/runtime/android/license.txt` or `assets/runtime/ios/license.txt`. For a desktop target, put both files in `assets/runtime/<macos|windows|linux>/`.

If Identixia provides a catalog with the grant, put it in the model folder before downloading or building.
After launch, open **License** or call `getLicenseStatus`. Confirm the license is active, the tier and binding
match the deployment, and the required operations are allowed. Renew before expiry.

| If activation fails | Check |
| --- | --- |
| Missing grant or model | The grant and catalog match the model set and are in the paths documented above. |
| Wrong machine, app, or domain | Match the target binding to the license or request a replacement. |
| Expired or operation denied | Check the expiry and edition in `getLicenseStatus`. |

## Documentation and support

- [Full project guide](DOCUMENTATION.html)
- [SDK integration guide](https://docs.identixia.com/face-sdk/integration-guide)
- [Licensing and support](https://docs.identixia.com/guides/request-a-license-and-support)
