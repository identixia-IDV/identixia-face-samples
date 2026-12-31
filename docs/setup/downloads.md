# Get a license, grant, packages, and models <a href="#get-a-license-grant-packages-and-models" id="get-a-license-grant-packages-and-models"></a>

[Start the Docker server](https://docs.identixia.com/facesdk/deployment/docker) · [Explore face API examples](https://docs.identixia.com/facesdk/index-reference) · [Find a platform sample](https://github.com/identixia-IDV/identixia-face-samples#where-should-i-start)

Choose your platform and edition for **FaceSDK 2.0.4**. The [release](https://github.com/identixia-IDV/identixia-face-samples/releases/tag/v2.0.4) provides one project ZIP per platform and edition, ending in `-2.0.4.zip`. Native macOS projects are inside the corresponding Desktop download.

For the Python service ZIP, download [identixia-service-full-2.0.4.zip](https://github.com/identixia-IDV/identixia-face-samples/releases/download/v2.0.4/identixia-service-full-2.0.4.zip), [identixia-service-full-2.0.4-models-1.zip](https://github.com/identixia-IDV/identixia-face-samples/releases/download/v2.0.4/identixia-service-full-2.0.4-models-1.zip) and [identixia-service-full-2.0.4-models-2.zip](https://github.com/identixia-IDV/identixia-face-samples/releases/download/v2.0.4/identixia-service-full-2.0.4-models-2.zip). Extract into one parent folder and retain the directory structure.

Compare each archive with its entry in [SHA256SUMS.txt](https://github.com/identixia-IDV/identixia-face-samples/releases/download/v2.0.4/SHA256SUMS.txt) before extraction. Use `sha256sum FILE.zip` on Linux, `shasum -a 256 FILE.zip` on macOS or `Get-FileHash FILE.zip -Algorithm SHA256` in PowerShell. If a digest differs, discard that download and retrieve the matching revision again.

For repeatable source builds, use the [revision 2 source](https://github.com/identixia-IDV/identixia-face-samples/tree/61d841c247d78c2c8de6d06bacde5254175a53ea).

## Choose a download path <a href="#choose-a-download-path" id="choose-a-download-path"></a>

| Path | Included | Setup |
| --- | --- | --- |
| [2.0.4 project ZIP](https://github.com/identixia-IDV/identixia-face-samples/releases/tag/v2.0.4) | Project source, Identixia SDK artifacts, and its model set | Extract the ZIP. For the server, extract its companion model ZIPs in the same parent folder. Follow the bundled README for licensing and any build tools or third-party dependencies. |
| [Git source checkout](https://github.com/identixia-IDV/identixia-face-samples) | Project source, configuration, and setup scripts | Fetch the models and any server or desktop SDK runtimes from Cloudflare R2. Install the managed SDK packages from the registry or Git tag named in the project README. Then build or run the project. |

To start from source, clone the samples repository and enter the project you want. This example selects the Full browser project:

```sh
git clone https://github.com/identixia-IDV/identixia-face-samples.git
cd identixia-face-samples
git checkout --detach 61d841c247d78c2c8de6d06bacde5254175a53ea
cd wasm/full
python3 scripts/fetch_models.py
npm install
```

For a server or desktop project, run `python3 scripts/fetch_sdk.py` in that project to download the native runtime. The [R2 manifest](https://downloads.identixia.com/facesdk/2.0.4/FILES.json) lists the exact model, runtime, binary, and binding paths available on R2. Managed packages use npm, GitHub Packages Maven, Swift Package Manager, the pinned Flutter Git tag, or NuGet. The project README tells you which one to use.

Both paths require your own `license.txt` and `grant.json`. If support sent a matching `catalog.ixm`, place it in the project's `models/` folder **before** running the model downloader.

## Request your deployment files <a href="#request-your-deployment-files" id="request-your-deployment-files"></a>

1. Follow the [license request guide](https://docs.identixia.com/document-sdk-samples-and-support/request-a-license-and-support) or contact your Identixia account representative. Specify Face SDK, the SDK version, platform, and edition (Full, Recognition, or Liveness). Say whether you need evaluation or production credentials.
2. Include the binding for the actual deployment. For a server or desktop host, send the `IXMC2.` machine code and specify physical host, VM, or Docker, and the number of SDK processes. For a mobile build, send the final Android application ID or iOS bundle ID, including any staging suffix. For a browser deployment, send the production and test hostnames. Request a binding for `localhost` if needed.
3. Ask for the matching `license.txt`, `grant.json`, and the catalog or model pack if one is issued. The key authorizes operations for that deployment. The grant and catalog must match the model set. GitHub Packages, npm, and other registry credentials are separate.

Use the **License** page of a running evaluation app to read a machine code. If you have no active license, use the service or desktop project guide to load the native runtime and call `python3 scripts/get_machine_code.py` directly. See the [licensing guide](licensing.md) for binding, activation status, and rejection reasons.

## Put the files in place <a href="#put-the-files-in-place" id="put-the-files-in-place"></a>

| Project type | Where to put the issued files |
| --- | --- |
| Server, desktop, WebAssembly, Android, iOS | Put `license.txt` and `grant.json` beside the sample's `config.yaml`. The native macOS sample uses its own `macos/` project folder and configuration. |
| Flutter for Android or iOS | Put the grant at `assets/runtime/grant.json` and the appropriate key at `assets/runtime/android/license.txt` or `assets/runtime/ios/license.txt`. |
| Flutter desktop | Put both files in `assets/runtime/macos/`, `assets/runtime/windows/` or `assets/runtime/linux/` for the target host. |
| React Native, Capacitor, Ionic, .NET MAUI | Use the project's `scripts/set_license.py` with `--grant` and the target's `--android` or `--ios` flag. This writes the values into the app workspace. Use a private build checkout and build or sync afterward. Follow the project guide for a supported desktop target. |

For example, to prepare a hybrid Android build:

```sh
python3 scripts/set_license.py --grant grant.json --android license-android.txt
```

Install the supplied `catalog.ixm` in the project's configured model directory if support issued one. Rebuild or restart after installing the files. Open **License** or call `getLicenseStatus` and confirm the license is active, the binding and tier are correct, and the operation is allowed. If activation is available through the License page or API, enter the license unchanged. The companion grant still needs to be installed.

## Restore model files <a href="#restore-model-files" id="restore-model-files"></a>

Use the project's model downloader in the folder that contains its configuration. A downloaded ZIP is also a source for the same edition's bundled models.

```sh
python3 scripts/fetch_models.py --check
python3 scripts/fetch_models.py
python3 scripts/fetch_models.py --check
```

The command checks the models listed by the sample against the [2.0.4 download manifest](https://downloads.identixia.com/facesdk/2.0.4/FILES.json). Repeat for the nested native macOS project if you are using that project. Preserve the catalog issued for your grant. If it is missing, restore it from the matching model pack or ask support for a replacement. A passing file check verifies the downloads; it does not verify that the grant can open them. Do not combine a grant from one release or edition with a different model set.

## Restore the SDK package <a href="#restore-the-sdk-package" id="restore-the-sdk-package"></a>

| Project | How to restore the dependency |
| --- | --- |
| Server or desktop | Run `python3 scripts/fetch_sdk.py` on the target host. The script also accepts a platform such as `linux-x86_64`. Reinstall Python dependencies with `python3 -m pip install -r requirements.txt`. |
| WebAssembly | Run `npm install` in the source project to install the pinned `@identixia/face-kit` and copy the WebAssembly files. For a ZIP, restore the bundled npm archive in `packages/` first if it is missing. |
| Android | Restore `maven/` from the matching ZIP or set `IDENTIXIA_MAVEN_USER` and `IDENTIXIA_MAVEN_TOKEN` for GitHub Packages with read access. Then run `gradle --refresh-dependencies assembleDebug`. |
| iOS and native macOS | Resolve the Swift package with `xcodebuild -resolvePackageDependencies -project Identixia.xcodeproj`. Use the [matching Apple release](https://github.com/identixia-IDV/identixia-face-apple/releases/tag/2.0.4) and keep the version pinned in the project. |
| Flutter | Run `flutter pub get`. Source projects pin the Git dependency to `v2.0.4-fix.1` for SDK 2.0.4. If the bundle's local plugin is missing, re-extract `packages/identixia_facesdk/` from the same ZIP. |
| React Native, Capacitor, Ionic | Restore any bundled npm archive from the matching ZIP and run `npm run setup`. A source checkout installs its pinned npm package. |
| .NET MAUI | Run `dotnet workload restore` and `dotnet restore`. The project pins `Identixia.FaceSdk` from NuGet. You can add the ZIP's `packages/` folder as a local NuGet source. |

If it still fails, send [technical support](https://docs.identixia.com/document-sdk-samples-and-support/contact-us) the SDK version, edition, deployment platform, error code, and the missing package or file path. Treat license keys, grants, registry tokens, and customer images as private.
