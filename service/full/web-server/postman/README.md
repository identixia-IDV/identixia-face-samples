# Postman — Identixia web server

Import these files into Postman to call the self-hosted workspace server (`python3 app.py`).

| File | Purpose |
|------|---------|
| `Identixia-Face-Suite.postman_collection.json` | Requests for `GET /config`, `GET /ready`, and `POST /execute` (`ix.face/1`) |
| `Identixia-Face-Suite.local.postman_environment.json` | Defaults: `baseUrl` `http://127.0.0.1:9470`, empty bearer token |

## Setup

1. Start the service: `python3 app.py` from the product folder (`projects/service/full` or your deployment).
2. In Postman: **Import** both JSON files. Select the **Identixia Face Suite (local)** environment.
3. Set **`imageBase64`**: paste the output of `base64 < selfie.jpg | tr -d '\n'` (macOS/Linux), or set **`imagePath`** to a local file path and use the collection pre-request script (enabled on image requests).
4. If `config.yaml` sets `server.token`, set **`faceToken`** in the environment (or export `FACE_TOKEN` on the server).

Every API call is one JSON body to **`POST {{baseUrl}}/execute`** with `"schema": "ix.face/1"` and an `operation` name. Images use `input.media.image.base64` unless the request notes another shape (probe/reference subjects).

Gallery requests use **`galleryId`** (`smoke-gallery` by default). Change it or delete the gallery between runs if you hit conflicts.