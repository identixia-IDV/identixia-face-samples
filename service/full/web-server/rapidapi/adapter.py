"""Private RapidAPI origin. Run behind HTTPS with uvicorn, bound to loopback."""
import asyncio
import base64
import binascii
import hmac
import http.client
import json
import os
from pathlib import Path

ROUTES = json.loads(Path(__file__).with_name("routes.json").read_text(encoding="utf8"))
MAX_BODY = 12 * 1024 * 1024
MAX_IMAGE = 4 * 1024 * 1024
SECRET = os.environ["RAPIDAPI_PROXY_SECRET"].encode()
TOKEN = os.environ["FACE_TOKEN"]
if not SECRET or not TOKEN or SECRET == TOKEN.encode():
    raise RuntimeError("Configure separate proxy and Face SDK secrets")


def execute(route, fields):
    def replace(value):
        if isinstance(value, dict):
            return {k: replace(v) for k, v in value.items()}
        if isinstance(value, list):
            return [replace(v) for v in value]
        if isinstance(value, str) and value.startswith("{{"):
            return fields[value[2:-2]]
        return value

    req = replace(route["template"])
    client = http.client.HTTPConnection("127.0.0.1", 9470, timeout=60)
    try:
        client.request("POST", "/execute", json.dumps(req), {
            "Content-Type": "application/json",
            "Authorization": "Bearer " + TOKEN,
        })
        response = client.getresponse()
        if response.status != 200:
            return (422, {"error": "Invalid SDK input"}) if response.status == 400 else (502, {"error": "Backend rejected request"})
        data = json.loads(response.read())
        if data.get("operation") != req["operation"] or data.get("schema") != "ix.face/1":
            return 502, {"error": "Unexpected response"}
        if data["metadata"]["status"] != 0:
            return 422, {"error": "Unable to process image"}
        return 200, {"operation": req["operation"], "result": data["result"]}
    except (OSError, http.client.HTTPException):
        return 503, {"error": "Face service unavailable"}
    except (KeyError, TypeError, ValueError, AttributeError):
        return 502, {"error": "Invalid response"}
    finally:
        client.close()


async def app(scope, receive, send):
    if scope["type"] != "http":
        raise RuntimeError("HTTP only")

    async def reply(status, data):
        body = json.dumps(data).encode()
        await send({"type": "http.response.start", "status": status, "headers": [
            (b"content-type", b"application/json"), (b"cache-control", b"no-store"),
            (b"content-length", str(len(body)).encode())]})
        await send({"type": "http.response.body", "body": body})

    headers = dict(scope["headers"])
    if not hmac.compare_digest(headers.get(b"x-rapidapi-proxy-secret", b""), SECRET):
        return await reply(403, {"error": "Forbidden"})
    route = ROUTES.get(scope["path"])
    if not route or scope["method"] != "POST":
        return await reply(404, {"error": "Unknown endpoint"})
    if headers.get(b"content-type", b"").split(b";", 1)[0].strip().lower() != b"application/json":
        return await reply(415, {"error": "JSON required"})
    body = bytearray()
    while True:
        message = await receive()
        if message["type"] == "http.disconnect":
            return
        body.extend(message["body"])
        if len(body) > MAX_BODY:
            return await reply(413, {"error": "Request exceeds 12 MiB"})
        if not message.get("more_body"):
            break
    try:
        fields = json.loads(body)
        if not isinstance(fields, dict) or set(fields) != set(route["inputs"]):
            return await reply(400, {"error": "Expected " + ", ".join(route["inputs"])})
        for value in fields.values():
            if not isinstance(value, str):
                raise ValueError()
            image = base64.b64decode(value, validate=True)
            if len(image) > MAX_IMAGE:
                return await reply(413, {"error": "Image exceeds 4 MiB"})
            if not image.startswith((b"\xff\xd8\xff", b"\x89PNG\r\n\x1a\n")):
                raise ValueError()
    except (ValueError, binascii.Error, RecursionError):
        return await reply(400, {"error": "Use raw JPEG or PNG Base64"})
    status, data = await asyncio.to_thread(execute, route, fields)
    await reply(status, data)
