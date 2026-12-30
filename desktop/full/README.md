# Windows, macOS, and Linux Face Recognition and Liveness Detection Sample | Identixia Face SDK

Identixia Face SDK 2.0.4 sample for Windows, macOS, and Linux, Full edition.

![Identixia Face SDK sample workspace](docs/screenshot.jpg)

Download the SDK and model bundle from [GitHub Releases](https://github.com/identixia-IDV/identixia-face-samples/releases/tag/v2.0.4).

## Quick start

**Requirements.** Python 3.9 or newer. On Windows, use `py -3` if `python3` is unavailable.



If support issued a catalog with your grant, place it at `models/catalog.ixm` first.

From this project folder, run `python3 scripts/fetch_models.py` to download the models.

Run `python3 scripts/fetch_sdk.py` to download your host's runtime.

Complete the [Licensing](#licensing) steps before running the project.



```sh
python3 -m pip install -r requirements.txt
python3 app.py
```

Open http://localhost:9470 and check **License**.

For the SwiftUI app, follow the separate [native macOS guide](macos/README.md).

## Licensing

[Request a license and grant](https://docs.identixia.com/guides/request-a-license-and-support) for the full edition and the machine running the SDK.
The public downloads contain no customer or evaluation credentials. Keep the files out of source control.

Place `license.txt` and `grant.json` next to this project's `config.yaml`.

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
