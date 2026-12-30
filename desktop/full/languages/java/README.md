# Identixia Java sample

Download [facesdk-native-2.0.4.jar](https://github.com/identixia-IDV/identixia-facesdk-java/releases/download/v2.0.4/facesdk-native-2.0.4.jar) into this folder before running the sample.

```sh
javac -cp facesdk-native-2.0.4.jar Run.java
java -cp ".;facesdk-native-2.0.4.jar" Run mobile.inspect.v1 request.json photo=photo.jpg
```

On macOS and Linux use `:` instead of `;` in the classpath. The JAR is `com.identixia:facesdk-native:2.0.4` from the public GitHub release. The sample loads the SDK for this computer from `../../sdk/lib/<platform>`, and the models and license that `../../config.yaml` names.
