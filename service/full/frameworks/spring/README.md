# Spring Boot face recognition and liveness REST API

[Use the prebuilt Docker server](../../DOCKER.md) for a quick evaluation. To integrate with Spring Boot, [set up the native SDK, models and license](../../README.md#quick-start) and run this sample from its own folder.

Download [facesdk-native-2.0.4.jar](https://github.com/identixia-IDV/identixia-facesdk-java/releases/download/v2.0.4/facesdk-native-2.0.4.jar) into this folder before running the sample.

```sh
gradle run
```

Java 21. It serves the workspace and `POST /execute` on port 9470, loads the SDK for this computer from `../../sdk/lib`, and reads `../../config.yaml`. `FACE_TOKEN` requires a bearer token.

[Face SDK API reference](https://docs.identixia.com/facesdk/index-reference) · [Request a license](https://docs.identixia.com/document-sdk-samples-and-support/request-a-license-and-support)
