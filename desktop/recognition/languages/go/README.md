# Identixia Go sample

```sh
go mod download
go run . mobile.inspect.v1 request.json photo=photo.jpg
```

Run it from this folder with a pipeline id, a request JSON file, and image parts such as `photo=/path/photo.jpg`. It loads the SDK for this computer from `../../sdk/lib/<platform>`, and the models and license that `../../config.yaml` names. cgo links the folder of GOOS and GOARCH.
