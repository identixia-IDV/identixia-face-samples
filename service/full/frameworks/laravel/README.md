# Identixia on Laravel

Start the SDK service first (`python3 app.py` in the product folder, port 9470), then:

```sh
composer install --no-dev
php -d post_max_size=32M -S 127.0.0.1:9472 -t public router.php
```

Open http://127.0.0.1:9472. Laravel forwards each request, with its bearer token, to the service named by
`IDENTIXIA_UPSTREAM` (default `http://127.0.0.1:9470/execute`).
