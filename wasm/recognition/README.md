# WebAssembly Face Recognition SDK

**Identixia FaceSDK 2.0.4 · Recognition edition**

Use a JavaScript app in your browser using WebAssembly to compare two portraits and see how the similarity score changes when you switch people. Inference runs locally in the browser.

[Run the sample](#quick-start) · [Try the tests](#evaluate-the-results) · [Troubleshooting](#troubleshooting) · [Integration guide](https://docs.identixia.com/facesdk/products/wasm/wasm-recognition)

<details>
<summary>Preview the WebAssembly sample workspace</summary>

<img src="docs/screenshot.jpg" width="650" alt="Identixia Recognition sample workspace with face detection controls" />

</details>

## Quick start

**First test** — Compare two photos of the same person, then replace one with a different person’s portrait. Check the score and match decision. Use photos from consenting testers. [See expected results](#evaluate-the-results).

**What you need** — Python 3.9+ and a modern browser. A source checkout also needs Node.js and npm. On Windows, replace `python3` with `py -3` if needed.

### 1. Download the sample

**Project ZIP** — Extract the [2.0.4 project bundle](https://github.com/identixia-IDV/identixia-face-samples/releases/download/v2.0.4/identixia-wasm-recognition-2.0.4.zip). If the web kit is missing, restore the bundled package and run `npm install`. Keep the bundled models and SDK files. Continue to step 2.

<details>
<summary>Developer setup from a Git clone</summary>

**Git checkout** — [Clone the samples repository](https://github.com/identixia-IDV/identixia-face-samples#readme) if you haven’t already. Run these commands from the repository root with Python 3.9+. If support issued a catalog, put it in `wasm/recognition/models/catalog.ixm` before fetching models.

```sh
cd wasm/recognition
python3 scripts/fetch_models.py
python3 scripts/fetch_models.py --check
npm install
```

The model check should report a complete set. It does not validate your license.

</details>

### 2. Activate the sample

**Get your license identifier**

Run this command from the project folder with Python 3.9 or later. On Windows, use `py -3` in place of `python3`.

```sh
python3 scripts/get_machine_code.py
```

The helper lists configured hostnames. Request a license for the actual browser hostname, including `localhost` for local tests. Browser licenses do not use a machine code.

[Request an evaluation license](https://docs.identixia.com/document-sdk-samples-and-support/request-a-license-and-support) for **WebAssembly · Recognition · 2.0.4**. Include `localhost` for the development server and any deployment hostnames. A hostname excludes the scheme, port and path.

Place `license.txt` and `grant.json` beside this project’s `config.yaml` before starting or building the app. Keep the matching model catalog and grant together.

### 3. Launch the app

Run the following steps inside `wasm/recognition`. Use the extracted project folder if you downloaded a ZIP.

Serve the app from this folder.

```sh
python3 serve.py
```

Open [localhost:9473](http://localhost:9473). Allow camera access for live tests. Keep the terminal open. Press Ctrl+C when finished.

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

**Startup check.** Start the local server and keep its terminal open. Open the licensed hostname in the browser, usually `localhost`. If startup stalls, check that the browser can load `/identixia/face-kit/src/index.js`, `/models/catalog.ixm` and the matching credentials from this server.

| Symptom | Check first |
| --- | --- |
| The camera or engine fails to start | Open the localhost URL instead of a file URL. Allow camera access. Check the licensed hostname and the network panel for missing model or WASM files. |
| License is inactive | Confirm the edition and deployment identifier. Use the matching grant and catalog. Restart the service or rebuild the app after changing packaged files. |
| Models fail to load | From the project folder run `python3 scripts/fetch_models.py --check`. Restore the matching release if files are missing. Keep any separately issued catalog. |
| No usable face | Try one front-facing portrait with even lighting and a visible, unobstructed face. Check [capture guidance](https://docs.identixia.com/facesdk/api/capture). |

[Contact support](https://docs.identixia.com/document-sdk-samples-and-support/contact-us) with the version, platform, failed step and redacted error code. Keep keys, grants, tokens and personal photos out of public issues.

## Integrate FaceSDK

Open [DOCUMENTATION.html](DOCUMENTATION.html) in a browser after downloading the project. For the SDK calls, see [integration code](https://docs.identixia.com/facesdk/products/wasm/wasm-recognition#integrate-the-sdk), the [API reference](https://docs.identixia.com/facesdk/index-reference) and [request examples](https://docs.identixia.com/facesdk/api/index). Use the [evaluation worksheet](https://github.com/identixia-IDV/identixia-face-samples/blob/main/docs/evaluation.md) to compare trials. [Compare editions](https://docs.identixia.com/facesdk/face-sdk/editions) before choosing a license.
