# PHP face recognition and liveness detection sample for server

Use Identixia Face SDK with PHP to process a request locally. First [prepare the server SDK, models and license](../../README.md#quick-start). Then run the commands below from this folder.

```sh
composer install
php -d ffi.enable=true run.php face.analyze.v1 request.json photo=photo.jpg
```

Run it from this folder with a pipeline id, a request JSON file, and image parts such as `photo=/path/photo.jpg`. It loads the SDK for this computer from `../../sdk/lib/<platform>`, and the models and license that `../../config.yaml` names.

[Face SDK API reference](https://docs.identixia.com/facesdk/index-reference) · [Request a license](https://docs.identixia.com/document-sdk-samples-and-support/request-a-license-and-support)
