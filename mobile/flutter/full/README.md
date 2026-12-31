# Flutter Face Recognition and Liveness Detection SDK

**Identixia FaceSDK 2.0.4 · Full edition**

Use a Flutter app on Android or iOS to compare two portraits and check whether a live selfie passes a liveness challenge. Inference runs on the device.

[Run the sample](#quick-start) · [Try the tests](#evaluate-the-results) · [Troubleshooting](#troubleshooting) · [Integration guide](https://docs.identixia.com/facesdk/products/flutter/flutter-full)

<details>
<summary>Preview the Flutter sample workspace</summary>

<img src="docs/screenshot.jpg" width="248" alt="Identixia Full sample workspace with face detection controls" />

</details>

## Quick start

**First test** — Detect a face in a portrait, compare two photos of the same person and try a live selfie. Use photos from consenting testers. [See expected results](#evaluate-the-results).

**Flutter desktop.** On Windows, Flutter plugins need symbolic link support. If Flutter reports a symlink error, enable Developer Mode in Windows Settings or use a build machine that supports symlinks. From the project folder, run `python3 scripts/fetch_sdk.py` on the target computer. Keep the models and `catalog.ixm` together in `models/`. Put the desktop `license.txt` and `grant.json` in `assets/runtime/windows/`, `assets/runtime/linux/` or `assets/runtime/macos/`. Run `flutter pub get` and then `flutter run -d windows` or `flutter run -d linux`. For macOS, build with `flutter build macos`, then run `bash macos/bundle_sdk.sh "/path/to/built.app"` with the actual app path before opening it.

**What you need** — Flutter with Dart 3.6+, plus JDK 17 and Android SDK 35 for Android or macOS, Xcode and CocoaPods for iOS. Use Python 3.9+ for setup scripts. On Windows, replace `python3` with `py -3` if needed.

### 1. Download the sample

**Project ZIP** — Extract the [2.0.4 project bundle](https://github.com/identixia-IDV/identixia-face-samples/releases/download/v2.0.4/identixia-flutter-full-2.0.4.zip). Keep the bundled models and SDK files. Continue to step 2.

<details>
<summary>Developer setup from a Git clone</summary>

**Git checkout** — [Clone the samples repository](https://github.com/identixia-IDV/identixia-face-samples#readme) if you haven’t already. Run these commands from the repository root with Python 3.9+. If support issued a catalog, put it in `mobile/flutter/full/models/catalog.ixm` before fetching models.

```sh
cd mobile/flutter/full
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

The helper prints the configured sample ID. Confirm the final Android `applicationId` or iOS bundle identifier for your build, including any debug suffix. Mobile licenses do not use a machine code. For a desktop deployment, run `python3 scripts/fetch_sdk.py` from the project folder if the desktop SDK is missing. Then run `python3 scripts/get_machine_code.py --desktop` on the target computer with its native SDK installed. Send the resulting `IXMC2.` code privately.

[Request an evaluation license](https://docs.identixia.com/document-sdk-samples-and-support/request-a-license-and-support) for **Flutter · Full · 2.0.4**. Send the final Android application ID or iOS bundle identifier for each target, including debug suffixes.

Place `grant.json` in `assets/runtime/` and `license.txt` in `assets/runtime/android/` or `assets/runtime/ios/`. Rebuild after changing either file. Keep the matching model catalog and grant together.

### 3. Launch the app

Run the following steps inside `mobile/flutter/full`. Use the extracted project folder if you downloaded a ZIP.

Connect a phone, check that it appears in the device list and select it when prompted.

```sh
flutter pub get
flutter devices
flutter run
```

For iOS, set the Runner signing team in Xcode before the first device build.

## Evaluate the results

Open **License** and confirm the edition is active. Use photos of consenting testers only. Prepare two different, well-lit photos of one person and a portrait of another person. Allow camera access for liveness tests.

| Test | What to do | What to look for |
| --- | --- | --- |
| Find one face | In **Face Detection**, choose a clear portrait and run detection. | One face box around the subject. If there are several, retake the photo with one person in frame. |
| Check an empty frame | Repeat with a photo of a blank wall. | No face should be detected. Record any false detection separately from an input error. |
| Match the same person | Open **1:1 Verification**. Choose two different photos of the same tester and select **Verify**. | Record the similarity score and decision. A clear matching pair should usually pass. |
| Compare different people | Keep the first portrait and replace only the second with another tester’s photo. | Expect a lower score and usually a failed match. Record exceptions and keep the threshold fixed. |
| Check a live selfie | In **Liveness**, capture a fresh selfie and run the passive check. | Record the score and verdict. Repeat in the lighting you expect customers to use. |
| Test a presentation | With permission, present a printed portrait to the camera and repeat the same check. | The expected outcome is rejection. Record an accepted print separately from a capture that found no face. |
| Follow a challenge | In **Active Liveness**, start a check and follow the prompts. Then try again without completing the prompts. | Compare the completed result with the incomplete or timed-out attempt. Only a completed, successful check should count as a pass. |

**How to evaluate** — Record the device, edition, lighting, input type, threshold, expected outcome, actual outcome and elapsed time. Separate first-load time from repeat runs. Count accepted mismatches and rejected matches separately. A small trial checks the workflow. Use representative test data before setting production thresholds.

## Troubleshooting

**Startup check.** For Windows development, keep the supplied path settings. If a build tool or native SDK cannot open a path containing non-ASCII characters, retry from a short folder such as `C:\Identixia`. For a desktop build, install the Windows runtime before requesting a machine code. Mobile builds use the final application identifier.

| Symptom | Check first |
| --- | --- |
| Flutter cannot find the device or assets | Run `flutter devices`. Check the selected platform’s license path and rebuild after adding files. |
| License is inactive | Confirm the edition and deployment identifier. Use the matching grant and catalog. Restart the service or rebuild the app after changing packaged files. |
| Models fail to load | From the project folder run `python3 scripts/fetch_models.py --check`. Restore the matching release if files are missing. Keep any separately issued catalog. |
| No usable face | Try one front-facing portrait with even lighting and a visible, unobstructed face. Check [capture guidance](https://docs.identixia.com/facesdk/api/capture). |

[Contact support](https://docs.identixia.com/document-sdk-samples-and-support/contact-us) with the version, platform, failed step and redacted error code. Keep keys, grants, tokens and personal photos out of public issues.

## Integrate FaceSDK

Open [DOCUMENTATION.html](DOCUMENTATION.html) in a browser after downloading the project. For the SDK calls, see [integration code](https://docs.identixia.com/facesdk/products/flutter/flutter-full#integrate-the-sdk), the [API reference](https://docs.identixia.com/facesdk/index-reference) and [request examples](https://docs.identixia.com/facesdk/api/index). Use the [evaluation worksheet](https://github.com/identixia-IDV/identixia-face-samples/blob/main/docs/evaluation.md) to compare trials. [Compare editions](https://docs.identixia.com/facesdk/face-sdk/editions) before choosing a license.
