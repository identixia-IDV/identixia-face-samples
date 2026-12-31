# Test the Identixia face recognition REST API in Postman

[Start the Face SDK server](../../DOCKER.md) and keep your API token private. Use the collection below to test authenticated requests.

Import these files into Postman to call the self-hosted workspace server (Docker or Python).

| File | Purpose |
|------|---------|
| `Identixia-Face-Suite.postman_collection.json` | Requests for `GET /config`, `GET /ready`, and `POST /execute` (`ix.face/1`) |
| `Identixia-Face-Suite.local.postman_environment.json` | Defaults: `baseUrl` `http://127.0.0.1:9470`, empty bearer token |

## Setup

1. Start [Docker](../../DOCKER.md) or run `python3 app.py` from the Python service folder. Use one server at a time.
2. In Postman: **Import** both JSON files. Select the **Identixia Face Suite (local)** environment.
3. Set **`imageBase64`**: paste the output of `base64 < selfie.jpg | tr -d '\n'` (macOS/Linux), or set **`imagePath`** to a local file path and use the collection pre-request script (enabled on image requests).
4. Set `faceToken` to the bearer token your server uses. For the Docker quick start, read `FACE_TOKEN` in the terminal that started the container. Keep it in a private local environment.

Every API call is one JSON body to **`POST {{baseUrl}}/execute`** with `"schema": "ix.face/1"` and an `operation` name. Images use `input.media.image.base64` unless the request notes another shape (probe/reference subjects).

Gallery requests use **`galleryId`** (`smoke-gallery` by default). Change it or delete the gallery between runs if you hit conflicts.

[Face SDK API reference](https://docs.identixia.com/facesdk/index-reference) · [Request a license](https://docs.identixia.com/document-sdk-samples-and-support/request-a-license-and-support)
