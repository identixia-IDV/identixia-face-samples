# Windows, macOS, and Linux Face Recognition and Liveness Detection Sample | Identixia Face SDK

Identixia Face SDK 2.0.4 sample for Windows, macOS, and Linux, Full edition.

![Identixia Face SDK sample workspace](docs/screenshot.jpg)

Download the SDK and model bundle from [GitHub Releases](https://github.com/identixia-IDV/identixia-face-samples/releases/tag/v2.0.4).

## Quick start

**Requirements.** Python 3.9 or newer. On Windows, use `py -3` if `python3` is unavailable.



The Git checkout contains project source and configuration. It leaves out models, installed SDK packages, and build output. Restore the models and SDK separately before building.

If support issued a catalog with your grant, place it at `models/catalog.ixm` first.

From this project folder, run `python3 scripts/fetch_models.py` to download the models from [Cloudflare R2](https://downloads.identixia.com/facesdk/2.0.4/FILES.json).

Download the host's native SDK from R2 with `python3 scripts/fetch_sdk.py`.

Complete the [Licensing](#licensing) steps before running the project.



```sh
python3 -m pip install -r requirements.txt
python3 app.py
```

Open http://localhost:9470 and check **License**.

For the SwiftUI app, follow the separate [native macOS guide](macos/README.md).

## Licensing

### Request the license and grant

Use the [Identixia license and support page](https://docs.identixia.com/guides/request-a-license-and-support) or your account contact. Request the Face SDK **Full** edition for **Windows, macOS, and Linux**, version **2.0.4**. Say whether the request is for evaluation or production, and include the binding information below.

On the deployment machine, get its `IXMC2.` machine code from the License page if an evaluation app is already running. If you do not have a working license yet, first restore the native runtime as described under [Restore downloads](#restore-downloads). Read the machine code directly from that runtime. This macOS arm64 example uses Python 3 and does not open the models:

```sh
python3 -c 'import ctypes, sys; sdk = ctypes.CDLL(sys.argv[1]); buf = ctypes.create_string_buffer(4096); rc = sdk.ix_face_machine_code(buf, len(buf)); sys.exit(f"Machine code unavailable ({rc})") if rc else print(buf.value.decode())' "./sdk/lib/macos-arm64/libidentixia_face.dylib"
```

Use the runtime built for the host. Linux uses `libidentixia_face.so`; Windows uses `identixia_face.dll`. On Windows, run the sample on the target machine and use its License page if the Python command cannot load the SDK dependencies. For a VM or container, get the code in the intended deployment environment and tell support about VMs, containers, and the number of SDK processes. A Linux container should use the host machine ID mounted read-only.

Ask for the matching `license.txt` and `grant.json`, plus the model catalog or versioned model archive if one is issued for your license. The license authorizes the deployment and edition. The grant lets the SDK open the licensed model set. A package-registry token only downloads packages. Public source and ZIPs do not include deployment credentials.

### Install and activate



Place `license.txt` and `grant.json` next to this project's `config.yaml`.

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

Run `python3 scripts/fetch_sdk.py` on the target host to restore its versioned native library. Pass a platform name such as `linux-x86_64` to stage a different host. Run `python3 -m pip install -r requirements.txt` for the sample's Python dependencies. For the Java sample, download its SDK JAR from the [matching Java release](https://github.com/identixia-IDV/identixia-facesdk-java/releases/tag/v2.0.4) into the Java sample's folder.

Restart or rebuild the project after restoring the dependency. To diagnose a failure, report the version, platform, edition, missing file or package name, and the error to [Identixia support](https://docs.identixia.com/guides/request-a-license-and-support). Keep credentials out of the report.

## Documentation and support

- [Full project guide](DOCUMENTATION.html)
- [SDK integration guide](https://docs.identixia.com/face-sdk/integration-guide)
- [Licensing and support](https://docs.identixia.com/guides/request-a-license-and-support)
