# Test the Identixia Face SDK REST API in Postman

Run a first check with **no photo upload**. The collection includes 45 requests covering all 39 operations in Server Full 2.0.4, plus readiness, configuration, alternative inputs and error handling.

## Import and run

1. [Start Server Full](../../DOCKER.md) or use an existing licensed instance. Wait for `modelsReady` at [the local readiness endpoint](http://127.0.0.1:9470/ready).
2. Save the [Postman collection](Identixia-Face-Suite.postman_collection.json) and [local environment](Identixia-Face-Suite.local.postman_environment.json). On GitHub use **Download raw file**. In the Postman desktop app, import both JSON files.
3. Select **Identixia Face SDK • Local**. Set the local value of `faceToken` to your server token without the Bearer prefix. Leave `baseUrl` at `http://127.0.0.1:9470` for a local server. Use a trusted HTTPS address for a remote deployment.
4. Run **01 • Start here**. Expect an active license, a ready server and zero faces in the supplied grey JPEG. Run **09 • Error handling** to check that missing credentials return 401 and unknown operations return 400.

Use a current Postman version with `pm.execution.skipRequest()`. Use a private environment. Keep tokens, license keys, images, templates and results out of shared workspaces, exports and source control. The responses saved with the requests are illustrative contract examples.

## Try your own photos

Use consenting test subjects. Set `imageBase64` to one portrait and `referenceBase64` to a second. Use the raw Base64 string without a data URL prefix. This command copies a photo as Base64 in Windows PowerShell.

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path .\selfie.jpg).Path)) | Set-Clipboard
```

On Linux or macOS, run the following in a private terminal and copy the output.

```bash
base64 < selfie.jpg | tr -d '\r\n'
```

Run **compareFaces** and **verifyFace** twice. Use two photos of the same person first, then change the reference to a different person. Compare the similarity score and decision. HTTP 200 indicates a response. Check `metadata.status` for execution errors and `result` for the biometric decision. A failed match can be a successful API call.

## Test by folder

| Folder | Inputs and sequence |
| --- | --- |
| 02 · Analysis | Set `imageBase64` for detection, pose, landmarks, quality, age, attributes, crop and analysis. |
| 03 · Verification | Add `referenceBase64` for comparison and verification. Template extraction needs the probe only. The sample threshold is 0.7. |
| 04 · Passive liveness | Test a selfie. For the temporal example set `frame1` through `frame5` to five consecutive Base64 images. |
| 05 · Active challenge | Set `allowChallenge=true`. Start once. Follow each prompt, set `liveFrameBase64` to a fresh frame and submit repeatedly. The collection rotates the frame token and clears the submitted frame. Finish when the phase is checking, then verify the result token. Use the browser workspace for real-time camera tests. |
| 06 · Capture | Set `allowSessions=true`. Start, submit one or more images, read events, then get a best shot if a track exists. Set `trackId` from the events if needed. Choose finish or cancel. Start a new session to test the other ending. |
| 07 · Gallery | On an isolated test server set `allowGalleryWrites=true`. Create a new disposable gallery, read its status, enroll a photo and list entries. Search and identify using a different probe. Build and publish only on a service that supports indexing. Wait for the index build before publishing. |
| 08 · Workflows | Validate the configured pipeline before submitting the two photos. Set `pipeline` to match your licensed recognition method. |
| 10 · Administration | Keep the machine code private. Only a native service can activate a license. Set `licenseKey` and `allowActivation=true` only when you intend to replace its license. Docker uses mounted files. |

**Cleanup** — The gallery is retained unless you explicitly enable `allowDelete=true` and send the removal and deletion requests for that test gallery. Delete only a disposable gallery. Reset all permission switches and clear private variables when finished. Missing inputs and disabled actions are skipped. Run each folder individually to control sequencing.

[Face SDK API reference](https://docs.identixia.com/facesdk/index-reference) · [RapidAPI provider files](../rapidapi/README.md)
