# Identixia C++ sample

```sh
cmake -S . -B build && cmake --build build
```

`build/Identixia` is the sample. Run it from this folder with a pipeline id, a request JSON file, and image parts such as `photo=/path/photo.jpg`. It loads the SDK for this computer from `../../sdk/lib/<platform>`, and the models and license that `../../config.yaml` names.
