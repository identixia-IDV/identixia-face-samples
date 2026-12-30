"""FastAPI entry point for the parent evaluation project."""
import hmac
import sys
from pathlib import Path

from fastapi import FastAPI, Request, HTTPException
from fastapi.responses import FileResponse
from starlette.concurrency import run_in_threadpool

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from app import TOKEN, execute

service = FastAPI(title="Identixia FaceSDK")
ASSETS = {
    "/": ("index.html", "text/html"),
    "/config": ("project.json", "application/json"),
    "/active.js": ("active.js", "text/javascript"),
    "/liveness-client.js": ("liveness-client.js", "text/javascript"),
    "/theme.css": ("theme/identixia.css", "text/css"),
    "/logo.png": ("theme/logo.png", "image/png"),
    "/logo-white.png": ("theme/logo-white.png", "image/png"),
    "/favicon.png": ("theme/favicon.png", "image/png"),
}


@service.post("/execute")
@service.post("/api/face/execute")
@service.post("/api/face/v1/{route:path}")
async def run(request: Request):
    # app.py always has a token: FACE_TOKEN, server.token in config.yaml, or a random one.
    if not hmac.compare_digest(request.headers.get("authorization", "").encode(), ("Bearer " + TOKEN).encode()):
        raise HTTPException(status_code=401, detail="Unauthorized")
    body = await request.body()
    if len(body) > 32 * 1024 * 1024:
        raise HTTPException(status_code=413, detail="Request exceeds 32 MB")
    try:
        import json
        return await run_in_threadpool(execute, json.loads(body))
    except Exception as error:
        raise HTTPException(status_code=400, detail=str(error)) from error


@service.get("/{asset:path}")
def asset(asset: str):
    selected = ASSETS.get("/" + asset)
    if not selected:
        raise HTTPException(status_code=404, detail="Unknown route")
    return FileResponse(ROOT / selected[0], media_type=selected[1])
