# RapidAPI provider setup for the Identixia Face SDK

[Download the OpenAPI 3.0.3 definition](identixia-face.openapi.json) to configure a private provider draft. It describes 13 image endpoints for detection, quality, attributes, verification and passive liveness. The included adapter translates these operations to the licensed server’s private dispatcher. No marketplace listing or public backend is created by importing this file.

## Run the private adapter

1. [Start the full Face SDK image](../../DOCKER.md) on the same host. Keep port 9470 on loopback. Check that your license and commercial agreement cover the intended hosted service.
2. Use Python 3.10+ in an isolated environment. Keep `adapter.py` and `routes.json` together. In this folder, install the ASGI server and start the adapter after configuring the two environment variables below.
3. Set `FACE_TOKEN` to the private backend token and `RAPIDAPI_PROXY_SECRET` to the proxy secret configured by Rapid Runtime. Use a secrets manager. Never distribute either value to subscribers.

```bash
python -m pip install -r requirements.txt
python -m uvicorn adapter:app --host 127.0.0.1 --port 9480 --lifespan off --no-access-log --limit-concurrency 4
```

For local testing before import, use a temporary random proxy secret. Replace it with the provider secret before connecting Rapid Runtime. Deploy a TLS reverse proxy in front of **port 9480 only**. Restrict ingress to your gateway, limit request size and rate, and disable logging of image bodies, credentials and responses. Configure CPU and memory limits appropriate for the server. Keep the private SDK port inaccessible from the internet.

## Import the definition

1. Replace `https://your-origin.example.com` under `servers` in a private copy of the JSON with your adapter’s public HTTPS origin. The paths already include `/v1`.
2. Import the OpenAPI document into your private RapidAPI provider project. Check the base URL, paths and JSON body schemas. Use the [OpenAPI import guide](https://docs.rapidapi.com/docs/adding-and-updating-openapi-documents) and [gateway settings](https://docs.rapidapi.com/docs/hub-listing-gateway-tab).
3. Configure Rapid Runtime to send its `X-RapidAPI-Proxy-Secret`. Subscribers use their own RapidAPI credentials with the gateway. The adapter authenticates the proxy, selects the operation from a fixed route and attaches the backend token itself.
4. Test `POST /v1/detect-faces` with the grey JPEG example supplied in the definition. Expect an empty faces array. A direct call without the configured proxy header should return 403.

## Request format

Use `application/json` with `imageBase64` for one JPEG or PNG. Comparison and verification also require `referenceBase64`. Each decoded file is limited to 4 MiB. The total JSON limit is 12 MiB. The adapter returns `operation` and `result`. A completed verification can return a negative decision. Invalid images and backend failures return a sanitized error.

The provider interface deliberately excludes license management, machine identifiers, gallery data, templates, tracking sessions and stateful challenges. Use the [private Postman collection](../postman/README.md) for full service coverage. Do not forward arbitrary requests to `/execute`.
