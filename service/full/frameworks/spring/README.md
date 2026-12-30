# Identixia on Spring Boot

Download [facesdk-native-2.0.4.jar](https://github.com/identixia-IDV/identixia-facesdk-java/releases/download/v2.0.4/facesdk-native-2.0.4.jar) into this folder before running the sample.

```sh
gradle run
```

Java 21. It serves the workspace and `POST /execute` on port 9470, loads the SDK for this computer from `../../sdk/lib`, and reads `../../config.yaml`. `FACE_TOKEN` requires a bearer token.
