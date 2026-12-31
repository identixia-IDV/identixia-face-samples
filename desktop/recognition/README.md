# Face Recognition SDK for Windows, Linux and macOS

**Identixia FaceSDK 2.0.4 · Recognition edition**

Use a local desktop application on Windows, Linux or macOS to compare two portraits and see how the similarity score changes when you switch people. Images are processed on this computer.

[Run the sample](#quick-start) · [Try the tests](#evaluate-the-results) · [Troubleshooting](#troubleshooting) · [Integration guide](https://docs.identixia.com/facesdk/products/desktop/desktop-recognition)

<details>
<summary>Preview the Windows, Linux and macOS sample workspace</summary>

<img src="docs/screenshot.jpg" width="650" alt="Identixia Recognition sample workspace with face detection controls" />

</details>

## Quick start

**First test** — Compare two photos of the same person, then replace one with a different person’s portrait. Check the score and match decision. Use photos from consenting testers. [See expected results](#evaluate-the-results).

**What you need** — Python 3.9+ with pip for the source app. Match the native runtime to your OS and CPU. On Windows, replace `python3` with `py -3` if needed.

### 1. Download the sample

**Project ZIP** — Extract the [2.0.4 project bundle](https://github.com/identixia-IDV/identixia-face-samples/releases/download/v2.0.4/identixia-desktop-recognition-2.0.4.zip). Keep the bundled models and SDK files. Continue to step 2.

<details>
<summary>Developer setup from a Git clone</summary>

**Git checkout** — [Clone the samples repository](https://github.com/identixia-IDV/identixia-face-samples#readme) if you haven’t already. Run these commands from the repository root with Python 3.9+. If support issued a catalog, put it in `desktop/recognition/models/catalog.ixm` before fetching models.

```sh
cd desktop/recognition
python3 scripts/fetch_models.py
python3 scripts/fetch_models.py --check
python3 scripts/fetch_sdk.py
```

The model check should report a complete set. It does not validate your license.

</details>

### 2. Activate the sample

**Get your license identifier**

Run this command from the project folder with Python 3.9 or later. On Windows, use `py -3` in place of `python3`.

```sh
python3 scripts/get_machine_code.py
```

Run it on the target computer or inside the deployment container. Copy the `IXMC2.` code and send it privately with your license request. The helper uses the native SDK and needs no license or models.

[Request an evaluation license](https://docs.identixia.com/document-sdk-samples-and-support/request-a-license-and-support) for **Windows, Linux and macOS · Recognition · 2.0.4**. Send the `IXMC2.` machine code from the target computer privately. If the app cannot start yet, use the [machine-code command](https://docs.identixia.com/facesdk/products/desktop/desktop-recognition#request-the-license-and-grant) after restoring the runtime.

Place `license.txt` and `grant.json` beside this project’s `config.yaml` before starting or building the app. Keep the matching model catalog and grant together.

### 3. Launch the app

Run the following steps inside `desktop/recognition`. Use the extracted project folder if you downloaded a ZIP.

Create an isolated environment with `python3 -m venv .venv`. Activate it with `. .venv/bin/activate` on macOS or Linux, or `.venv\Scripts\Activate.ps1` in Windows PowerShell.

```sh
python3 -m pip install -r requirements.txt
python3 app.py
```

Wait for the application window. If it does not open, use the private URL printed in the terminal. The native macOS project has its own [SwiftUI guide](https://docs.identixia.com/facesdk/products/macos/macos-recognition).

## Evaluate the results

Open **License** and confirm the edition is active. Use photos of consenting testers only. Prepare two different, well-lit photos of one person and a portrait of another person.

| Test | What to do | What to look for |
| --- | --- | --- |
| Find one face | In **Face Detection**, choose a clear portrait and run detection. | One face box around the subject. If there are several, retake the photo with one person in frame. |
| Check an empty frame | Repeat with a photo of a blank wall. | No face should be detected. Record any false detection separately from an input error. |
| Match the same person | Open **1:1 Verification**. Choose two different photos of the same tester and select **Verify**. | Record the similarity score and decision. A clear matching pair should usually pass. |
| Compare different people | Keep the first portrait and replace only the second with another tester’s photo. | Expect a lower score and usually a failed match. Record exceptions and keep the threshold fixed. |

**How to evaluate** — Record the device, edition, lighting, input type, threshold, expected outcome, actual outcome and elapsed time. Separate first-load time from repeat runs. Count accepted mismatches and rejected matches separately. A small trial checks the workflow. Use representative test data before setting production thresholds.

## Troubleshooting

**Startup check.** Keep the terminal open while you use the workspace in Edge, Chrome or another external browser. Press Ctrl+C to stop the server. If no window appears, run `python app.py --no-window` and open the complete private URL printed in the terminal. If the Windows SDK cannot read a custom models or grant path, use the default project folders or a short ASCII-only location such as `C:\Identixia`.

| Symptom | Check first |
| --- | --- |
| The native library cannot load | Check the runtime architecture and its dependencies. On Windows, check the Visual C++ runtime. |
| License is inactive | Confirm the edition and deployment identifier. Use the matching grant and catalog. Restart the service or rebuild the app after changing packaged files. |
| Models fail to load | From the project folder run `python3 scripts/fetch_models.py --check`. Restore the matching release if files are missing. Keep any separately issued catalog. |
| No usable face | Try one front-facing portrait with even lighting and a visible, unobstructed face. Check [capture guidance](https://docs.identixia.com/facesdk/api/capture). |

[Contact support](https://docs.identixia.com/document-sdk-samples-and-support/contact-us) with the version, platform, failed step and redacted error code. Keep keys, grants, tokens and personal photos out of public issues.

## Integrate FaceSDK

Open [DOCUMENTATION.html](DOCUMENTATION.html) in a browser after downloading the project. For the SDK calls, see [integration code](https://docs.identixia.com/facesdk/products/desktop/desktop-recognition#integrate-the-sdk), the [API reference](https://docs.identixia.com/facesdk/index-reference) and [request examples](https://docs.identixia.com/facesdk/api/index). Use the [evaluation worksheet](https://github.com/identixia-IDV/identixia-face-samples/blob/main/docs/evaluation.md) to compare trials. [Compare editions](https://docs.identixia.com/facesdk/face-sdk/editions) before choosing a license.
