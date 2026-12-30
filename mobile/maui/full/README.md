# .NET MAUI Face Recognition and Liveness Detection Sample | Identixia Face SDK

Identixia Face SDK 2.0.4 sample for .NET MAUI, Full edition.

![Identixia Face SDK sample workspace](docs/screenshot.jpg)

Download the SDK and model bundle from [GitHub Releases](https://github.com/identixia-IDV/identixia-face-samples/releases/tag/v2.0.4).

## Quick start

**Requirements.** .NET 10 and the MAUI workload for your target. iOS builds require macOS and Xcode.



The Git checkout contains project source and configuration. It leaves out models, installed SDK packages, and build output. Restore the models and SDK separately before building.

If support issued a catalog with your grant, place it at `models/catalog.ixm` first.

From this project folder, run `python3 scripts/fetch_models.py` to download the models from [Cloudflare R2](https://downloads.identixia.com/facesdk/2.0.4/FILES.json).

Run `dotnet restore` to resolve the pinned `Identixia.FaceSdk` from NuGet.

Complete the [Licensing](#licensing) steps before running the project.



```sh
dotnet workload restore
dotnet build -t:Run -f net10.0-android
```

For a supported desktop target, the project README and SDK integration guide describe the platform-specific build.

## Licensing

### Request the license and grant

Use the [Identixia license and support page](https://docs.identixia.com/guides/request-a-license-and-support) or your account contact. Request the Face SDK **Full** edition for **.NET MAUI**, version **2.0.4**. Say whether the request is for evaluation or production, and include the binding information below.

Send the final Android `applicationId` and/or the iOS bundle identifier. Use the identifiers from the build variant you will ship. Debug or staging variants may add a suffix; request bindings for those separately. If you are using this project on a supported desktop target, request a desktop key for the target machine code instead.

Ask for the matching `license.txt` and `grant.json`, plus the model catalog or versioned model archive if one is issued for your license. The license authorizes the deployment and edition. The grant lets the SDK open the licensed model set. A package-registry token only downloads packages. Public source and ZIPs do not include deployment credentials.

### Install and activate

Set the matching application or bundle ID in the project and configure your own signing team before building.

From the project folder, run the command below with your own files. Include only the platform flags you need. For a supported desktop target, place both files in `desktop/<macos|windows|linux>/`.

```sh
python3 scripts/set_license.py --grant grant.json --android license-android.txt --ios license-ios.txt
```

Keep the license on one line as issued. Keep the grant and its matching catalog together. If support sends `catalog.ixm`, install it before fetching or replacing model files. For hybrid mobile builds, the setup helper writes credentials into the app workspace source; run it in a private build checkout before building or syncing the app. Keep the resulting files and original credentials out of public repositories and logs.

Start or rebuild the app after installing the files. Open **License** or call `getLicenseStatus` and check `active`, `tier`, `boundTo`, `expiry`, and the required operations. If the app offers **Activate** or `activateLicense`, enter the issued key there; the matching grant still has to be installed. For a renewal or model update, ask whether the grant and catalog must also change.

| If activation fails | What to do |
| --- | --- |
| `not_activated` or `malformed` | Check the license path and copy the entire key as issued. |
| `wrong_device`, `wrong_app`, or `wrong_domain` | Compare the deployed machine code, final app ID, or browser hostname with the request. Ask for a key with the correct binding. |
| `grant_locked` or a missing model error | Restore the matching grant, catalog, and model set. See [Restore downloads](#restore-downloads). |
| `expired` or operation denied | Check the expiry, tier, and allowed operations. Ask for a renewal or the edition you need. |

## Restore downloads

### Missing or damaged models

From this folder, use the included downloader to check and restore the model files named in `project.json` or `assets/project.json`. It verifies the model files against the versioned manifest.

```sh
python3 scripts/fetch_models.py --check
python3 scripts/fetch_models.py
python3 scripts/fetch_models.py --check
```

The first check can report missing files. The downloader repairs files for this release and leaves an existing catalog in place. For a license-specific model set, restore the archive and catalog issued by support. If your catalog is missing, recover it from the matching bundle or ask support for another copy. A successful file check does not confirm that your grant can open those models. Do not mix models, catalogs, and grants across releases or editions.

If you need to download files manually, use [the 2.0.4 download manifest](https://downloads.identixia.com/facesdk/2.0.4/FILES.json). Keep the paths under `models/` as listed and verify SHA-256 checksums. Restore the matching catalog before building or starting the app.

### Missing SDK package or runtime

Run `dotnet workload restore` and `dotnet restore`. The project pins `Identixia.FaceSdk` from NuGet. If you are using the bundled `.nupkg`, restore the `packages/` directory from the matching ZIP and add it as a local NuGet source while keeping the sources for third-party dependencies enabled. For a supported desktop target, run `python3 scripts/fetch_sdk.py` on that host to populate the native desktop runtime directory before building.

Restart or rebuild the project after restoring the dependency. To diagnose a failure, report the version, platform, edition, missing file or package name, and the error to [Identixia support](https://docs.identixia.com/guides/request-a-license-and-support). Keep credentials out of the report.

## Documentation and support

- [Full project guide](DOCUMENTATION.html)
- [SDK integration guide](https://docs.identixia.com/face-sdk/integration-guide)
- [Licensing and support](https://docs.identixia.com/guides/request-a-license-and-support)
