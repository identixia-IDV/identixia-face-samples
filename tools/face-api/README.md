# Interactive face recognition and liveness API examples

[Start Server Full with Docker](../../service/full/DOCKER.md) for live calls or browse the examples offline.

Open `index.html` directly to browse examples without a server. Search by operation or C function. Select **Device SDK** for local SDK pseudocode or **C function** for signatures and call fragments where available.

**Send a local request** — [Start Server Full](https://docs.identixia.com/facesdk/deployment/docker) on port `9470`. In a second terminal at the sample repository root, set `FACE_TOKEN` to the same bearer token. Run the following command with Python 3.

```bash
python tools/face-api/serve.py
```

Open [the local explorer](http://127.0.0.1:9472/), select **Server Full · JSON**, choose your test files and click **Send request**. The response panel displays the HTTP status, round-trip time and actual response. Use only authorized test images. Press Ctrl+C to stop the explorer.

The Python helper uses only the standard library. It binds to loopback and sends selected requests to `http://127.0.0.1:9470/execute`. Do not expose either port publicly. The token stays in the process environment. Copying JSON preserves attachment names. The helper replaces them with Base64 only when sending.

If the response is `401`, check that both processes use the same token. A `502` indicates the service could not be reached. For `503`, set the token and restart the helper. After HTTP `200`, check `metadata.status` and the operation result.

![Face SDK request editor and example response](preview.png)

## Operations you can send

`getLicenseStatus`, `detectFaces`, `assessFaceQuality`, `detectPresentationAttack`, `estimateHeadPose`, `getFaceLandmarks`, `compareFaces`, `verifyFace`, `analyzeFaces`, `estimateAge`, `getFaceAttributes`, `detectDeepfake`.

Other calls are reference examples. Sample values, policies and IDs may differ from your installation. [Read the API reference](https://docs.identixia.com/facesdk/index-reference).

[Face SDK API reference](https://docs.identixia.com/facesdk/index-reference) · [Request a license](https://docs.identixia.com/document-sdk-samples-and-support/request-a-license-and-support)
