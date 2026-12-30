# Identixia PHP sample

```sh
composer install
php -d ffi.enable=true run.php mobile.inspect.v1 request.json photo=photo.jpg
```

Run it from this folder with a pipeline id, a request JSON file, and image parts such as `photo=/path/photo.jpg`. It loads the SDK for this computer from `../../sdk/lib/<platform>`, and the models and license that `../../config.yaml` names.
