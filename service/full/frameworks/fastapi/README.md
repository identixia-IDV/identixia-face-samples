# Identixia on FastAPI

```sh
pip install -r requirements.txt
FACE_TOKEN=secret uvicorn server:app --port 9470
```

It serves the workspace and `POST /execute` on port 9470, loads the SDK for this computer from `../../sdk/lib`, and reads `../../config.yaml`. `FACE_TOKEN` requires a bearer token.
