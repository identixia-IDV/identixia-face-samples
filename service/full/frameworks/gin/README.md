# Identixia on Gin

```sh
go mod tidy && go run .
```

It serves the workspace and `POST /execute` on port 9470, loads the SDK for this computer from `../../sdk/lib`, and reads `../../config.yaml`. `FACE_TOKEN` requires a bearer token. cgo links the folder of GOOS and GOARCH.
