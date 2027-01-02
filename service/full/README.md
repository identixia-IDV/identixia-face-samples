# Face Recognition and Liveness Detection REST API

Run face verification and selfie liveness checks on your own server. Images stay on the host you choose.

**Try the REST API in Docker** · [Pull and run the prebuilt image](DOCKER.md) on Linux x86-64 or WSL2. The models are included. [Get a Docker license](DOCKER.md#get-a-trial-license) or [preview API examples](https://github.com/identixia-IDV/identixia-face-samples/tree/main/tools/face-api) before installing.

<details>
<summary>Already licensed? Show the Docker run command</summary>

Save `license.txt` and `grant.json` in the same folder. Open a terminal there as a regular user and paste this block. It pulls the full image, creates private access tokens and starts a local server.

```bash
docker pull identixia/face-sdk:2.0.4
export FACE_TOKEN="$(openssl rand -hex 32)"
docker run -d --name identixia-face \
  --user "$(id -u):$(id -g)" --read-only --cap-drop ALL \
  -p 127.0.0.1:9470:9470 \
  -v /etc/machine-id:/etc/machine-id:ro \
  --mount "type=bind,src=$PWD/license.txt,dst=/app/license.txt,readonly" \
  --mount "type=bind,src=$PWD/grant.json,dst=/app/grant.json,readonly" \
  -e FACE_TOKEN -e IDENTIXIA_LIVENESS_SECRET="$(openssl rand -hex 32)" \
  identixia/face-sdk:2.0.4
```

Wait for `docker logs -f identixia-face` to show **listening on port 9470**. Open [the local workspace](http://127.0.0.1:9470/) and use [these sign-in instructions](DOCKER.md#try-a-selfie).

</details>

**Test the API** · [Postman collection](web-server/postman/README.md) · [RapidAPI and OpenAPI files](web-server/rapidapi/README.md)

**Prefer Python?** Follow the [Python sample setup](#quick-start) below. [View the integration guide](https://docs.identixia.com/facesdk/products/service-full).

## Quick start

**First test** — Detect a face in a portrait, compare two photos of the same person and try a live selfie. Use photos from consenting testers. [See expected results](#evaluate-the-results).

**Python sample requirements** — Python 3.9+ with pip and a compatible native runtime. Use a private terminal on the licensed machine. On Windows, replace `python3` with `py -3` if needed.

### 1. Download the sample

**Project ZIP** — Extract the [2.0.4 project bundle](https://github.com/identixia-IDV/identixia-face-samples/releases/download/v2.0.4/identixia-service-full-2.0.4.zip). Also download [model archive 1](https://github.com/identixia-IDV/identixia-face-samples/releases/download/v2.0.4/identixia-service-full-2.0.4-models-1.zip) and [model archive 2](https://github.com/identixia-IDV/identixia-face-samples/releases/download/v2.0.4/identixia-service-full-2.0.4-models-2.zip). Extract all three archives into the same parent directory. Keep the bundled models and SDK files. Continue to step 2.

<details>
<summary>Developer setup from a Git clone</summary>

**Git checkout** — [Clone the samples repository](https://github.com/identixia-IDV/identixia-face-samples#readme) if you haven’t already. Run these commands from the repository root with Python 3.9+. If support issued a catalog, put it in `service/full/models/catalog.ixm` before fetching models.

```sh
cd service/full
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

[Request an evaluation license](https://docs.identixia.com/document-sdk-samples-and-support/request-a-license-and-support) for **Python REST API · Full · 2.0.4**. Send the `IXMC2.` machine code from the target computer privately. If the app cannot start yet, use the [machine-code command](https://docs.identixia.com/facesdk/products/service-full#request-the-license-and-grant) after restoring the runtime.

Place `license.txt` and `grant.json` beside this project’s `config.yaml` before starting or building the app. Keep the matching model catalog and grant together.

### 3. Launch the app

Run the following steps inside `service/full`. Use the extracted project folder if you downloaded a ZIP.

Create an isolated environment with `python3 -m venv .venv`. Activate it with `. .venv/bin/activate` on macOS or Linux, or `.venv\Scripts\Activate.ps1` in Windows PowerShell.

```sh
python3 -m pip install -r requirements.txt
python3 app.py --host 127.0.0.1 --port 9470
```

Open the **full local URL** printed by the service in the same computer’s browser. It normally starts with `http://127.0.0.1:9470/`. Keep the token fragment private. Leave the terminal open until you finish, then press Ctrl+C.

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
| Check the API | Follow the [HTTP client example](https://docs.identixia.com/facesdk/index/quick-start) using the same test portraits. | Compare the face count and verification verdict with the workspace. A 401 indicates an authentication problem. |

**How to evaluate** — Record the device, edition, lighting, input type, threshold, expected outcome, actual outcome and elapsed time. Separate first-load time from repeat runs. Count accepted mismatches and rejected matches separately. A small trial checks the workflow. Use representative test data before setting production thresholds.

## Troubleshooting

**Startup check.** Check the startup message and the License tab before testing. An inactive license or locked grant means the workspace is reachable but inference is unavailable. Confirm the license is for this host and the grant matches the model catalog. On Windows, keep the model and grant files in the project or use a short ASCII-only folder if the native runtime cannot open custom paths.

| Symptom | Check first |
| --- | --- |
| A request returns 401 | Use the private URL printed by the running process. The bearer token and the SDK license serve different purposes. |
| License is inactive | Confirm the edition and deployment identifier. Use the matching grant and catalog. Restart the service or rebuild the app after changing packaged files. |
| Models fail to load | From the project folder run `python3 scripts/fetch_models.py --check`. Restore the matching release if files are missing. Keep any separately issued catalog. |
| No usable face | Try one front-facing portrait with even lighting and a visible, unobstructed face. Check [capture guidance](https://docs.identixia.com/facesdk/api/capture). |

[Contact support](https://docs.identixia.com/document-sdk-samples-and-support/contact-us) with the version, platform, failed step and redacted error code. Keep keys, grants, tokens and personal photos out of public issues.

## Integrate FaceSDK

Open [DOCUMENTATION.html](DOCUMENTATION.html) in a browser after downloading the project. For the SDK calls, see [integration code](https://docs.identixia.com/facesdk/products/service-full#integrate-the-sdk), the [API reference](https://docs.identixia.com/facesdk/index-reference) and [request examples](https://docs.identixia.com/facesdk/api/index). Use the [evaluation worksheet](https://github.com/identixia-IDV/identixia-face-samples/blob/main/docs/evaluation.md) to compare trials. [Compare editions](https://docs.identixia.com/facesdk/face-sdk/editions) before choosing a license.
