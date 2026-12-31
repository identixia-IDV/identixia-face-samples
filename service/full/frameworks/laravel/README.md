# Laravel face recognition and liveness REST API

[Use the prebuilt Docker server](../../DOCKER.md) for a quick evaluation. To integrate with Laravel, [set up the native SDK, models and license](../../README.md#quick-start) and run this sample from its own folder.

Start the SDK service first (`python3 app.py` in the product folder, port 9470), then:

```sh
composer install --no-dev
php -d post_max_size=32M -S 127.0.0.1:9472 -t public router.php
```

Open http://127.0.0.1:9472. Laravel forwards each request, with its bearer token, to the service named by
`IDENTIXIA_UPSTREAM` (default `http://127.0.0.1:9470/execute`).

[Face SDK API reference](https://docs.identixia.com/facesdk/index-reference) · [Request a license](https://docs.identixia.com/document-sdk-samples-and-support/request-a-license-and-support)
