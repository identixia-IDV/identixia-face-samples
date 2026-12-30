# React Native Face Recognition and Liveness Detection Sample | Identixia Face SDK

Identixia Face SDK 2.0.4 sample for React Native, Full edition.

![Identixia Face SDK sample workspace](docs/screenshot.jpg)

Download the SDK and model bundle from [GitHub Releases](https://github.com/identixia-IDV/identixia-face-samples/releases/tag/v2.0.4).

## Quick start

**Requirements.** Node.js and npm, the Android toolchain for Android, and Xcode and CocoaPods for iOS.



If support issued a catalog with your grant, place it at `models/catalog.ixm` first.

From this project folder, run `python3 scripts/fetch_models.py` to download the models.

Complete the [Licensing](#licensing) steps before running the project.



```sh
npm run setup
npm run android  # or npm run ios on macOS
```

For a supported desktop target, the project README and SDK integration guide describe the platform-specific build.

## Licensing

[Request a license and grant](https://docs.identixia.com/guides/request-a-license-and-support) for the full edition and the Android application ID or iOS bundle ID. Set your own application or bundle ID and signing team before building.
The public downloads contain no customer or evaluation credentials. Keep the files out of source control.

From the project folder, run the command below with your own files. Include only the platform flags you need. For a supported desktop target, place both files in `desktop/<macos|windows|linux>/`.

```sh
python3 scripts/set_license.py --grant grant.json --android license-android.txt --ios license-ios.txt
```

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
