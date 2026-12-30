# Get a license, grant, packages, and models

Use the [Face SDK sample repository](https://github.com/identixia-IDV/identixia-face-samples) to choose your platform and edition. A source checkout gets its packages from their registries and its models and native desktop runtimes from Cloudflare R2. The [2.0.4 release ZIPs](https://github.com/identixia-IDV/identixia-face-samples/releases/tag/v2.0.4) include the Identixia runtime and model files. The server project uses companion model ZIPs. Extract them into the same parent folder as the server ZIP.

## Request your deployment files

1. Open [Request a license and support](https://docs.identixia.com/guides/request-a-license-and-support) or contact your Identixia account representative. Specify Face SDK, the SDK version, platform, and edition (Full, Recognition, or Liveness). Say whether you need evaluation or production credentials.
2. Include the binding for the actual deployment. For a server or desktop host, send the `IXMC2.` machine code and specify physical host, VM, or Docker, and the number of SDK processes. For a mobile build, send the final Android application ID or iOS bundle ID, including any staging suffix. For a browser deployment, send the production and test hostnames. Request a binding for `localhost` if needed.
3. Ask for the matching `license.txt`, `grant.json`, and the catalog or model pack if one is issued. The key authorizes operations for that deployment. The grant and catalog must match the model set. GitHub Packages, npm, and other registry credentials are separate.

Use the **License** page of a running evaluation app to read a machine code. If you have no active license, use the service or desktop project guide to load the native runtime and call `ix_face_machine_code` directly. See the [licensing guide](licensing.md) for binding, activation status, and rejection reasons.

## Put the files in place

| Project type | Where to put the issued files |
| --- | --- |
| Server, desktop, WebAssembly, Android, iOS | Put `license.txt` and `grant.json` beside the sample's `config.yaml`. The native macOS sample uses its own `macos/` project folder and configuration. |
| Flutter for Android or iOS | Put the grant at `assets/runtime/grant.json` and the appropriate key at `assets/runtime/android/license.txt` or `assets/runtime/ios/license.txt`. |
| Flutter desktop | Put both files in `assets/runtime/<macos\|windows\|linux>/` for that host. |
| React Native, Capacitor, Ionic, .NET MAUI | Use the project's `scripts/set_license.py` with `--grant` and the target's `--android` or `--ios` flag. This writes the values into the app workspace. Use a private build checkout and build or sync afterward. Follow the project guide for a supported desktop target. |

For example, to prepare a hybrid Android build:

```sh
python3 scripts/set_license.py --grant grant.json --android license-android.txt
```

Install the supplied `catalog.ixm` in the project's configured model directory if support issued one. Rebuild or restart after installing the files. Open **License** or call `getLicenseStatus` and confirm the license is active, the binding and tier are correct, and the operation is allowed. If activation is available through the License page or API, enter the license unchanged. The companion grant still needs to be installed.

## Restore model files

Use the project's model downloader in the folder that contains its configuration. A downloaded ZIP is also a source for the same edition's bundled models.

```sh
python3 scripts/fetch_models.py --check
python3 scripts/fetch_models.py
python3 scripts/fetch_models.py --check
```

The command checks the models listed by the sample against the [2.0.4 download manifest](https://downloads.identixia.com/facesdk/2.0.4/FILES.json). Repeat for the nested native macOS project if you are using that project. Preserve the catalog issued for your grant. If it is missing, restore it from the matching model pack or ask support for a replacement. A passing file check verifies the downloads; it does not verify that the grant can open them. Do not combine a grant from one release or edition with a different model set.

## Restore the SDK package

| Project | How to restore the dependency |
| --- | --- |
| Server or desktop | Run `python3 scripts/fetch_sdk.py` on the target host. The script also accepts a platform such as `linux-x86_64`. Reinstall Python dependencies with `python3 -m pip install -r requirements.txt`. |
| WebAssembly | Run `npm install` in the source project to install the pinned `@identixia/face-kit` and copy the WebAssembly files. For a ZIP, restore the bundled npm archive in `packages/` first if it is missing. |
| Android | Restore `maven/` from the matching ZIP or set `IDENTIXIA_MAVEN_USER` and `IDENTIXIA_MAVEN_TOKEN` for GitHub Packages with read access. Then run `gradle --refresh-dependencies assembleDebug`. |
| iOS and native macOS | Resolve the Swift package with `xcodebuild -resolvePackageDependencies -project Identixia.xcodeproj`. Use the [matching Apple release](https://github.com/identixia-IDV/identixia-face-apple/releases/tag/2.0.4) and keep the version pinned in the project. |
| Flutter | Run `flutter pub get`. Source projects pin the Git dependency to `v2.0.4-fix.1` for SDK 2.0.4. If the bundle's local plugin is missing, re-extract `packages/identixia_facesdk/` from the same ZIP. |
| React Native, Capacitor, Ionic | Restore any bundled npm archive from the matching ZIP and run `npm run setup`. A source checkout installs its pinned npm package. |
| .NET MAUI | Run `dotnet workload restore` and `dotnet restore`. The project pins `Identixia.FaceSdk` from NuGet. You can add the ZIP's `packages/` folder as a local NuGet source. |

If it still fails, send support the SDK version, edition, deployment platform, error code, and the missing package or file path. Treat license keys, grants, registry tokens, and customer images as private.
