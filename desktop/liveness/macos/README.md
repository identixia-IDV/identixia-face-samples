# Native macOS Face Liveness Detection SDK

**Identixia FaceSDK 2.0.4 · Liveness edition**

Use a native SwiftUI app on your Mac to compare a live selfie with a printed portrait and try a guided camera challenge. Images are processed on this Mac.

[Run the sample](#quick-start) · [Try the tests](#evaluate-the-results) · [Troubleshooting](#troubleshooting) · [Integration guide](https://docs.identixia.com/facesdk/products/macos/macos-liveness)

<details>
<summary>Preview the Native macOS sample workspace</summary>

<img src="docs/screenshot.jpg" width="248" alt="Identixia Liveness sample workspace with face detection controls" />

</details>

## Quick start

**First test** — Try a live selfie, then repeat with a printed portrait. Compare the liveness decisions. Use photos from consenting testers. [See expected results](#evaluate-the-results).

**What you need** — A Mac with Xcode and a signing team. Install XcodeGen if you need to regenerate the project. Use Python 3.9+ for setup scripts. On Windows, replace `python3` with `py -3` if needed.

### 1. Download the sample

**Project ZIP** — Extract the [2.0.4 project bundle](https://github.com/identixia-IDV/identixia-face-samples/releases/download/v2.0.4/identixia-desktop-liveness-2.0.4.zip). Open the `macos/` subfolder of the Desktop edition. Keep the bundled models and SDK files. Continue to step 2.

<details>
<summary>Developer setup from a Git clone</summary>

**Git checkout** — [Clone the samples repository](https://github.com/identixia-IDV/identixia-face-samples#readme) if you haven’t already. Run these commands from the repository root with Python 3.9+. If support issued a catalog, put it in `desktop/liveness/macos/models/catalog.ixm` before fetching models.

```sh
cd desktop/liveness/macos
python3 scripts/fetch_models.py
python3 scripts/fetch_models.py --check
```

The model check should report a complete set. It does not validate your license.

</details>

### 2. Activate the sample

**Get your license identifier**

Run this command from the project folder with Python 3.9 or later. On Windows, use `py -3` in place of `python3`.

```sh
python3 scripts/get_machine_code.py
```

Run it on the target Mac. Copy the `IXMC2.` code and send it privately with your license request. The helper uses the native SDK and needs no license or models. Keep this folder inside the Desktop project so the helper can find the parent SDK.

[Request an evaluation license](https://docs.identixia.com/document-sdk-samples-and-support/request-a-license-and-support) for **Native macOS · Liveness · 2.0.4**. Send the `IXMC2.` machine code from the target computer privately. If the app cannot start yet, use the [machine-code command](https://docs.identixia.com/facesdk/products/macos/macos-liveness#request-the-license-and-grant) after restoring the runtime. Use the Desktop parent directory for that command.

Place `license.txt` and `grant.json` beside this project’s `config.yaml` before starting or building the app. Keep the matching model catalog and grant together.

### 3. Launch the app

Run the following steps inside `desktop/liveness/macos`. Use the extracted project folder if you downloaded a ZIP.

Open the included Xcode project.

```sh
open Identixia.xcodeproj
```

Choose your signing team, select **My Mac** and press **Run**. If the project needs regenerating after editing `project.yml`, run `xcodegen generate` first.

## Evaluate the results

Open **License** and confirm the edition is active. Use photos of consenting testers only. Prepare a well-lit, front-facing camera capture. Allow camera access for liveness tests.

| Test | What to do | What to look for |
| --- | --- | --- |
| Find one face | In **Face Detection**, choose a clear portrait and run detection. | One face box around the subject. If there are several, retake the photo with one person in frame. |
| Check an empty frame | Repeat with a photo of a blank wall. | No face should be detected. Record any false detection separately from an input error. |
| Check a live selfie | In **Liveness**, capture a fresh selfie and run the passive check. | Record the score and verdict. Repeat in the lighting you expect customers to use. |
| Test a presentation | With permission, present a printed portrait to the camera and repeat the same check. | The expected outcome is rejection. Record an accepted print separately from a capture that found no face. |
| Follow a challenge | In **Active Liveness**, start a check and follow the prompts. Then try again without completing the prompts. | Compare the completed result with the incomplete or timed-out attempt. Only a completed, successful check should count as a pass. |

**How to evaluate** — Record the device, edition, lighting, input type, threshold, expected outcome, actual outcome and elapsed time. Separate first-load time from repeat runs. Count rejected live captures and accepted presentations separately. A small trial checks the workflow. Use representative test data before setting production thresholds.

## Troubleshooting

**Startup check.** Before opening Xcode, run `python3 scripts/fetch_models.py --check` from this project. If the build cannot bundle models, confirm that `config.yaml` points to the folder containing `catalog.ixm` and all model files for this edition.

| Symptom | Check first |
| --- | --- |
| Xcode cannot resolve the SDK | Resolve Swift packages in Xcode. Check that you opened the nested macOS project and selected the Mac target. |
| License is inactive | Confirm the edition and deployment identifier. Use the matching grant and catalog. Restart the service or rebuild the app after changing packaged files. |
| Models fail to load | From the project folder run `python3 scripts/fetch_models.py --check`. Restore the matching release if files are missing. Keep any separately issued catalog. |
| No usable face | Try one front-facing portrait with even lighting and a visible, unobstructed face. Check [capture guidance](https://docs.identixia.com/facesdk/api/capture). |

[Contact support](https://docs.identixia.com/document-sdk-samples-and-support/contact-us) with the version, platform, failed step and redacted error code. Keep keys, grants, tokens and personal photos out of public issues.

## Integrate FaceSDK

Open [DOCUMENTATION.html](DOCUMENTATION.html) in a browser after downloading the project. For the SDK calls, see [integration code](https://docs.identixia.com/facesdk/products/macos/macos-liveness#integrate-the-sdk), the [API reference](https://docs.identixia.com/facesdk/index-reference) and [request examples](https://docs.identixia.com/facesdk/api/index). Use the [evaluation worksheet](https://github.com/identixia-IDV/identixia-face-samples/blob/main/docs/evaluation.md) to compare trials. [Compare editions](https://docs.identixia.com/facesdk/face-sdk/editions) before choosing a license.
