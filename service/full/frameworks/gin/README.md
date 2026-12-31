# Gin face recognition and liveness REST API

[Use the prebuilt Docker server](../../DOCKER.md) for a quick evaluation. To integrate with Gin, [set up the native SDK, models and license](../../README.md#quick-start) and run this sample from its own folder.

```sh
go mod tidy && go run .
```

It serves the workspace and `POST /execute` on port 9470, loads the SDK for this computer from `../../sdk/lib`, and reads `../../config.yaml`. `FACE_TOKEN` requires a bearer token. cgo links the folder of GOOS and GOARCH.

[Face SDK API reference](https://docs.identixia.com/facesdk/index-reference) · [Request a license](https://docs.identixia.com/document-sdk-samples-and-support/request-a-license-and-support)
