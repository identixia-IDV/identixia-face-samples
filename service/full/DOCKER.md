# Face recognition and liveness detection API for Docker

Run the Identixia Face SDK REST API and browser workspace on **Linux x86-64** or **Ubuntu in WSL2**. The 2.36 GB image includes the native SDK, 59 encrypted models and the standard catalog. Use Docker, Bash and OpenSSL. No Python setup or separate model download is required.

**New to Identixia?** [Get your trial license](#get-a-trial-license) or [preview example responses](https://github.com/identixia-IDV/identixia-face-samples/tree/main/tools/face-api) without installing the SDK.

## Start the server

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

## Try a selfie

1. Run `docker logs -f identixia-face`. Wait for **listening on port 9470**. Loading can take several minutes. Press Ctrl+C to leave the logs.
2. Open [the Face SDK workspace](http://127.0.0.1:9470/). Run `printf '%s\n' "$FACE_TOKEN"` in the same private terminal and paste the token when prompted. Keep it private.
3. Use a photo you have permission to process. Try face detection, then compare two portraits. Check the match decision and similarity score.

Stop with `docker stop identixia-face`. Resume with `docker start identixia-face`. The same token works after restarting this container.

## Get a trial license

Run this on the computer that will host the container. Docker pulls the image automatically if needed.

```bash
docker run --rm --network none \
  -v /etc/machine-id:/etc/machine-id:ro \
  identixia/face-sdk:2.0.4 machine-code
```

[Request an evaluation license](https://docs.identixia.com/document-sdk-samples-and-support/request-a-license-and-support) and send the `IXMC2.` code privately. Ask for **Face SDK Full 2.0.4 with Docker access**. Mention WSL2 or a virtual machine if applicable. Once you receive the files, [start the server](#start-the-server).

## More options

For a custom `catalog.ixm`, follow the [deployment guide](DOCKER-DEPLOYMENT.md#custom-catalog).

- [Docker Compose and production deployment](DOCKER-DEPLOYMENT.md) for durable secrets, health checks and upgrades.
- [Build from source](DOCKER-DEPLOYMENT.md#build-from-source) or [use the slim image](DOCKER-DEPLOYMENT.md#optional-slim-image) with external models.
- [Test REST API requests](https://docs.identixia.com/facesdk/index-reference) or [troubleshoot startup](DOCKER-DEPLOYMENT.md#troubleshooting).

**Upgrading from the 64 MB image?** Pull again and recreate the container. Remove the old `/app/models` directory mount to use the bundled models. Keep any custom catalog and matching grant.
