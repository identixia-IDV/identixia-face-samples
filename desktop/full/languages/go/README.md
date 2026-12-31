# Go face recognition and liveness detection sample for desktop

Use Identixia Face SDK with Go to process a request locally. First [prepare the desktop SDK, models and license](../../README.md#quick-start). Then run the commands below from this folder.

```sh
go mod download
go run . mobile.inspect.v1 request.json photo=photo.jpg
```

Run it from this folder with a pipeline id, a request JSON file, and image parts such as `photo=/path/photo.jpg`. It loads the SDK for this computer from `../../sdk/lib/<platform>`, and the models and license that `../../config.yaml` names. cgo links the folder of GOOS and GOARCH.

[Face SDK API reference](https://docs.identixia.com/facesdk/index-reference) · [Request a license](https://docs.identixia.com/document-sdk-samples-and-support/request-a-license-and-support)
