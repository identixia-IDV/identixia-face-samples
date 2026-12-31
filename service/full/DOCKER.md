# Identixia Face SDK for Docker

Run face detection, verification, identification, quality checks and active or passive liveness on your Linux server. The image includes the REST API, browser workspace, Python runtime, native SDK, 59 encrypted models and the standard catalog. Inference runs on the server. You do not need Python on the host.

[Docker Hub](https://hub.docker.com/r/identixia/face-sdk) · [Source and Compose file](https://github.com/identixia-IDV/identixia-face-samples/tree/main/service/full) · [REST API examples](https://docs.identixia.com/facesdk/api/index) · [Request a license](https://docs.identixia.com/document-sdk-samples-and-support/request-a-license-and-support)

**Before you start** — Use a Linux x86-64 host with Docker Engine, Bash, curl and OpenSSL. These commands also work in Ubuntu under WSL2 with Docker Engine running there. Use the same Linux shell and directory throughout. Allow at least 6 GB of free disk space for pulling and unpacking the full image. Start with 8 GB of available memory and measure your workload. This is the commercial Full server edition. It requires a Docker-enabled license and matching grant.

| Image | Models | When to use it |
| --- | --- | --- |
| `identixia/face-sdk:2.0.4` | Included | Pin this release |
| `identixia/face-sdk:latest` | Included | Follow the current full release |
| `identixia/face-sdk:slim` | External | Manage a separate model directory |

**Upgrading from the original 64 MB image?** Pull the image again and use the updated Compose file. Remove the old `/app/models` directory mount to use the bundled files. Preserve any custom catalog and follow step 3 before restarting.

## 1. Prepare the image

```bash
mkdir -p identixia-server
cd identixia-server
export IMAGE=identixia/face-sdk:2.0.4
```

The first two commands create and enter a dedicated deployment folder. `IMAGE` pins the tested SDK release. Choose one of the following ways to get the runtime.

### Pull a published image

Use `2.0.4` to pin the image or `identixia/face-sdk:latest` to follow new releases. `docker pull` downloads your selected image. See [available tags](https://hub.docker.com/r/identixia/face-sdk/tags).

```bash
docker pull "$IMAGE"
```

### Build locally from GitHub

If you prefer to build the image yourself, run these commands instead of `docker pull` in the deployment folder.

```bash
git clone --depth 1 https://github.com/identixia-IDV/identixia-face-samples.git samples
docker build -t "$IMAGE" samples/service/full
```

`git clone` gets the public sample source. `docker build` uses its Dockerfile to install the Python package and the matching Linux runtime, then downloads and checks the release models during the build. Use the clean checkout as the build context. Keep deployment inputs outside it. For Compose, use `cp samples/service/full/compose.yaml compose.yaml` instead of downloading the file again. Run `docker compose up -d --pull never` to use the local build.

## 2. Get the machine code

```bash
docker run --rm --network none \
  --mount type=bind,src=/etc/machine-id,dst=/etc/machine-id,readonly \
  "$IMAGE" machine-code
```

This one-time command prints an `IXMC2.` identifier for the target host without loading models. `--rm` removes the temporary container. `--network none` disables networking for this step. The read-only mount gives the SDK a stable host identity. Do not generate the code on a different computer.

Send the code privately with your [evaluation request](https://docs.identixia.com/document-sdk-samples-and-support/request-a-license-and-support). Specify Face SDK Full 2.0.4, Docker, whether the host is a VM and the number of concurrent SDK processes. One container here runs one SDK process. Obtain `license.txt`, `grant.json` and any separately issued `catalog.ixm`.

## 3. Verify the bundled models

```bash
mkdir -p deploy
docker run --rm --network none "$IMAGE" check-models
```

`mkdir` prepares a private deployment directory. The offline check verifies the hashes of all 59 encrypted models and confirms that `catalog.ixm` exists. The SDK validates the catalog against the grant at startup. The full image needs no model download or host model directory.

**Custom catalog only** — If support issued a replacement, store it as `deploy/catalog.ixm` and make it readable by group 10001. Add `--mount "type=bind,src=$PWD/deploy/catalog.ixm,dst=/app/models/catalog.ixm,readonly"` before `"$IMAGE" serve` in the CLI command. For Compose, add `- ./deploy/catalog.ixm:/app/models/catalog.ixm:ro` under `volumes`. Mount only that file so the bundled models remain visible.

## 4. Prepare private files

Copy the issued files into `deploy/license.txt` and `deploy/grant.json`. Keep this directory outside source control. Run the following in the deployment folder. On Linux systems without `sudo`, run the group change as root.

```bash
test -s deploy/license.txt && test -s deploy/grant.json && echo "Both files present"
(umask 077
 for key in FACE_TOKEN IDENTIXIA_LIVENESS_SECRET; do
   if [ ! -e "deploy/$key" ]; then openssl rand -hex 32 > "deploy/$key"; fi
 done)
sudo chgrp -R 10001 deploy
chmod 750 deploy
chmod 640 deploy/license.txt deploy/grant.json deploy/FACE_TOKEN deploy/IDENTIXIA_LIVENESS_SECRET
```

The first command checks for nonempty files. Continue only if both are present. `openssl` generates two independent random secrets without overwriting existing ones. `umask` restricts new file permissions. `chgrp` and `chmod` grant the container's group (10001) read access. Use a dedicated group and verify that unrelated users do not belong to it.

- `FACE_TOKEN` authenticates API requests and the browser workspace. It is separate from your SDK license.
- `IDENTIXIA_LIVENESS_SECRET` signs active-liveness results. Keep it private and stable across replicas. Keep each live challenge on one replica.
- The server accepts environment variables with these names in place of the two secret files. Environment values take precedence. Both values must be different and contain at least 32 printable ASCII characters without whitespace.

## 5. Start the service

Choose **one** startup method. Both publish port 9470 only on this computer.

### Docker Compose

```bash
curl -fL https://raw.githubusercontent.com/identixia-IDV/identixia-face-samples/main/service/full/compose.yaml -o compose.yaml
docker compose config --quiet
docker compose up -d
docker compose logs -f --tail 30
```

`curl` downloads the Compose file. Inspect it and confirm the image tag before running. `config --quiet` validates the configuration. `up -d` starts the service in the background. `logs -f` follows startup. Press Ctrl+C to leave the log viewer. Model loading took about 13 minutes on our WSL2 test host. Timing varies by CPU and memory.

### Docker CLI

```bash
docker run -d --name identixia-face \
  --read-only --cap-drop ALL --security-opt no-new-privileges \
  -p 127.0.0.1:9470:9470 \
  --mount type=bind,src=/etc/machine-id,dst=/etc/machine-id,readonly \
  --mount "type=bind,src=$PWD/deploy,dst=/run/identixia,readonly" \
  "$IMAGE" serve
docker logs -f --tail 30 identixia-face
```

`-d` detaches the container. `--name` gives it a stable name for logs and shutdown. The next three flags restrict filesystem writes and process privileges. `-p` maps the host's loopback port to the service. The mounts expose only the machine ID and deployment files, all read-only. `serve` validates the inputs, activates the SDK, loads models and opens the HTTP listener. It is the default command. The final command follows logs.

## 6. Verify the deployment

```bash
curl -fsS http://127.0.0.1:9470/ready
```

Wait for `"modelsReady": true`. The listener stays closed during warm-up. The image's `health` command checks this same field. Docker runs it every 30 seconds with a 15-minute startup allowance.

```bash
curl -fsS http://127.0.0.1:9470/execute \
  -H "Authorization: Bearer $(cat deploy/FACE_TOKEN)" \
  -H 'Content-Type: application/json' \
  --data '{"schema":"ix.face/1","operation":"getLicenseStatus","input":{}}'
```

This sends an authenticated POST request. Confirm `result.active` is true. Keep the response private. Open [the local workspace](http://127.0.0.1:9470/) and enter the contents of `deploy/FACE_TOKEN` when prompted. Use consenting test subjects. For remote clients, put a TLS gateway with access controls in front of the service. Keep health checks internal.

## Stop, restart and update

| Task | Compose | Docker CLI |
| --- | --- | --- |
| Show status | `docker compose ps -a` | `docker inspect --format '{{.State.Status}}' identixia-face` |
| Restart after replacing credentials | `docker compose restart` | `docker restart identixia-face` |
| Stop and remove the container | `docker compose down` | `docker stop identixia-face && docker rm identixia-face` |

Removing these containers leaves the host files intact. Update credentials on the host. In-container license activation is disabled. To upgrade, stage the updated image and matching license files. Change the image tag in Compose or `IMAGE`, recreate the container and repeat the checks. Keep the previous files for rollback.

## Optional slim image

Use this alternative only if you manage the models on the host. The `slim` tag tracks the current runtime. Keep the model set and grant matched to its SDK version. Use a separate deployment folder for this variant.

```bash
export IMAGE=identixia/face-sdk:slim
docker pull "$IMAGE"
mkdir -p models deploy
docker run --rm --user "$(id -u):$(id -g)" \
  --mount "type=bind,src=$PWD/models,dst=/app/models" \
  "$IMAGE" fetch-models
sudo chgrp -R 10001 models
chmod -R g+rX models
docker run --rm --network none \
  --mount "type=bind,src=$PWD/models,dst=/app/models,readonly" \
  "$IMAGE" check-models
```

`fetch-models` downloads missing files into the writable host directory and checks them against the release. If support provided a custom catalog, place it in `models/catalog.ixm` before downloading. The permission commands allow the container group to read the files. The last command verifies the mounted models offline.

Follow steps 2 and 4 for licensing and secrets. For Compose, download `compose.slim.yaml` in place of `compose.yaml` in step 5, keeping `-o compose.yaml`. For Docker CLI, add `--mount "type=bind,src=$PWD/models,dst=/app/models,readonly"` before `"$IMAGE" serve`. To build slim from the sample source, use `docker build --target slim -t "$IMAGE" samples/service/full`.

## Troubleshooting

| Symptom | Action |
| --- | --- |
| Missing or unreadable file | Confirm the source path exists, the filename and case match, and group 10001 can read it. |
| `no_machine_id` or `wrong_device` | Mount the same Linux host ID used to request the license. |
| `docker_denied`, `vm_denied` or `instance_limit` | Request the relevant deployment rights or reduce concurrent processes. |
| `grant_locked` or model initialization failure | Check the license, grant and catalog belong together. Run `check-models`. |
| HTTP 401 | Send the API token with the Bearer prefix. Check for an environment override. |
| Connection refused | Check logs for a startup error or wait for warm-up. The container exits on missing inputs, failed activation or model initialization failure. |
| Exit 137 | Check the container memory limit and host OOM logs before retrying. |

[Face SDK documentation](https://docs.identixia.com/facesdk/face-sdk) · [Sample projects](https://github.com/identixia-IDV/identixia-face-samples) · [Support](https://docs.identixia.com/document-sdk-samples-and-support/contact-us)
