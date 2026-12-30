import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:identixia_facesdk/identixia_facesdk.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

import 'support.dart';

class SDKError implements Exception {
  SDKError(this.message, {this.code, this.result});
  final String message;
  final String? code;
  final JSON? result;
  String get display => code == 'no_face' ? 'No face was found in the photo.' : message;
  @override
  String toString() => display;
}

SDKError asSDKError(Object error) => error is SDKError ? error : SDKError(error is PlatformException ? (error.message ?? error.code) : error.toString());

/// Runs workspace requests on the bundled Identixia SDK, or on an Identixia server in remote products.
class Engine {
  Engine._();
  static final instance = Engine._();
  static const runtime = MethodChannel('identixia_runtime');
  static const _runtime = runtime;

  JSON config = {};
  List<String> operations = [];
  final license = ValueNotifier<JSON>({});

  final _sdk = IdentixiaFaceSdk();
  String? _pipeline;
  bool _activated = false;
  String? _modelRoot;
  Directory? _data;
  Future<void> _queue = Future.value();

  Future<void> init() async {
    config = dict(jsonDecode(await rootBundle.loadString('assets/project.json')));
    operations = list(config['operations']).whereType<String>().toList();
    for (final op in ['getMachineCode', 'getLicenseStatus', 'activateLicense']) {
      if (!operations.contains(op)) operations.add(op);
    }
    try {
      Store.applyConfig(await rootBundle.loadString('assets/config.yaml'));
    } catch (_) {}
  }

  /// Opens every pipeline so later requests do not wait for models.
  Future<void> prepare({void Function(double progress, String message)? onProgress}) async {
    if (isRemote) {
      onProgress?.call(0.4, 'Connecting…');
      await call('getLicenseStatus');
      onProgress?.call(1, 'Ready');
      return;
    }
    const pipelines = ['mobile.inspect.v1', 'mobile.verify.v1', 'mobile.pad.v1', 'mobile.capture.v1'];
    for (var i = 0; i < pipelines.length; i++) {
      onProgress?.call(i / pipelines.length, 'Loading models ${i + 1} of ${pipelines.length}');
      await _open(pipelines[i]);
    }
    onProgress?.call(1, 'Ready');
  }

  String get name => text(config['name']) ?? 'Identixia Face SDK';
  String get target => (text(config['target']) ?? '').replaceFirst(RegExp('^(Android|iOS)'), Platform.isIOS ? 'iOS' : 'Android');
  String get feature => text(config['feature']) ?? '';
  bool get _desktop => Platform.isMacOS || Platform.isWindows || Platform.isLinux;
  String get _desktopRuntime => Platform.isWindows ? 'windows' : Platform.isLinux ? 'linux' : 'macos';
  int get modelFileCount => list(config['modelFiles']).length;
  bool get isRemote => target.toLowerCase().contains('server') || text(config['mode']) == 'combined';
  bool has(String op) => operations.contains(op);

  // Calls

  Future<JSON> call(String operation, [JSON body = const {}]) async {
    final request = merged({'schema': 'ix.face/1', 'operation': operation, 'input': <String, dynamic>{}}, body);
    final result = await raw(request);
    if (result['error'] is String) throw SDKError(result['error'] as String, result: result);
    if (failed(result)) {
      final error = dict(result['error']);
      throw SDKError(text(error['message']) ?? text(error['code']) ?? 'The operation failed.', code: text(error['code']), result: result);
    }
    if (operation == 'getLicenseStatus') license.value = dict(result['result']);
    return result;
  }

  /// Sends a request as-is and returns the SDK or server response without checking it.
  Future<JSON> raw(JSON request) async {
    final operation = text(request['operation']) ?? '';
    if (isRemote && !['getMachineCode', 'getLicenseStatus', 'activateLicense'].contains(operation)) {
      final image = _firstImage(request);
      if (image != null) {
        final inspection = await _local({'schema': 'ix.face/1', 'operation': 'detectFaces', 'input': {'image': image}});
        if (failed(inspection)) return inspection;
        if (list(dict(inspection['result'])['faces']).isEmpty) return {'error': 'No face detected locally.'};
      }
      return _remote(request);
    }
    return _local(request);
  }

  JSON? _firstImage(Object? value) {
    if (value is Map) {
      final o = dict(value);
      if (o['base64'] is String) return o;
      for (final child in o.values) {
        final found = _firstImage(child);
        if (found != null) return found;
      }
    }
    if (value is List) {
      for (final child in value) {
        final found = _firstImage(child);
        if (found != null) return found;
      }
    }
    return null;
  }

  Future<JSON> _remote(JSON request) async {
    final url = Uri.tryParse(Store.server);
    if (url == null || !['http', 'https'].contains(url.scheme)) return {'error': 'Use an HTTP or HTTPS server URL'};
    try {
      final response = await http.post(url, headers: {
        'Content-Type': 'application/json',
        if (Store.token.isNotEmpty) 'Authorization': 'Bearer ${Store.token}',
      }, body: jsonEncode(request)).timeout(const Duration(seconds: 120));
      final object = jsonDecode(utf8.decode(response.bodyBytes));
      return object is Map ? dict(object) : {'error': 'Server returned an invalid response'};
    } on FormatException {
      return {'error': 'Server returned an invalid response'};
    } catch (error) {
      return {'error': error.toString()};
    }
  }

  /// Runs SDK requests one at a time.
  Future<JSON> _local(JSON request) {
    final done = Completer<JSON>();
    _queue = _queue.then((_) async {
      try {
        done.complete(await _execute(request));
      } catch (error) {
        done.completeError(asSDKError(error));
      }
    });
    return done.future;
  }

  // SDK

  File get _savedLicense => File('${_data!.path}/identixia-license.txt');

  /// Switches to the pipeline this request needs. Opened pipelines stay loaded.
  Future<void> _open(String pipeline) async {
    if (_pipeline == pipeline) return;
    try {
      if (_data == null) {
        _data = await getApplicationSupportDirectory();
        await _data!.create(recursive: true);
        _modelRoot = await _runtime.invokeMethod<String>('modelRoot');
        final grant = await rootBundle.load(_desktop ? 'assets/runtime/$_desktopRuntime/grant.json' : 'assets/runtime/grant.json');
        await File('${_data!.path}/grant.json').writeAsBytes(grant.buffer.asUint8List(grant.offsetInBytes, grant.lengthInBytes));
      }
      _pipeline = null;
      final grantFile = File('${_data!.path}/grant.json').absolute.path;
      final grantPath = Platform.isWindows
          ? await _runtime.invokeMethod<String>('sdkPath', grantFile)
          : grantFile;
      await _sdk.open({'pipeline': pipeline, 'modelRoot': _modelRoot, 'licenseRef': grantPath});
      _pipeline = pipeline;
      if (!_activated) {
        _activated = true;
        final key = _savedLicense.existsSync()
            ? await _savedLicense.readAsString()
            : await rootBundle.loadString('assets/runtime/${Platform.isIOS ? 'ios' : Platform.isAndroid ? 'android' : _desktopRuntime}/license.txt');
        try {
          await _sdk.activate(key.trim());
        } catch (_) {
          // A device license can be installed through activateLicense.
        }
      }
    } catch (error) {
      throw SDKError('The SDK could not start: ${asSDKError(error).message}');
    }
  }

  Future<JSON> _execute(JSON request) async {
    final parts = <String, Uint8List>{};
    Object? collect(Object? value, String? preferred) {
      if (value is Map) {
        final o = dict(value);
        final encoded = o['base64'];
        if (encoded is String) {
          final Uint8List bytes;
          try {
            bytes = base64Decode(encoded);
          } catch (_) {
            throw SDKError('An image is not valid base64.');
          }
          final name = preferred ?? (parts.isEmpty ? 'photo' : parts.length == 1 ? 'portrait' : 'frame${parts.length}');
          parts[name] = bytes;
          return {'part': name};
        }
        return o.map((key, item) {
          if (key == 'frames' && item is List) {
            return MapEntry(key, [for (var i = 0; i < item.length; i++) collect(item[i], 'frame${i + 1}')]);
          }
          return MapEntry(key, collect(item, key == 'probe' ? 'photo' : key == 'reference' ? 'portrait' : preferred));
        });
      }
      if (value is List) return value.map((item) => collect(item, preferred)).toList();
      return value;
    }

    final prepared = dict(collect(request, null));
    final operation = text(prepared['operation']) ?? '';
    final pipeline = ['compareFaces', 'verifyFace', 'extractFaceTemplate'].contains(operation)
        ? 'mobile.verify.v1'
        : operation == 'detectPresentationAttack'
            ? 'mobile.pad.v1'
            : ['startSession', 'submitFrame', 'readSessionEvents', 'finishSession', 'cancelSession'].contains(operation)
                ? 'mobile.capture.v1'
                : 'mobile.inspect.v1';
    await _open(pipeline);
    final result = await _sdk.execute(prepared, parts);
    if (operation == 'activateLicense' && (number(dict(result['metadata'])['status']) ?? -1) >= 0) {
      final key = text(prepared['license']);
      if (key != null) await _savedLicense.writeAsString(key, flush: true);
    }
    return dict(result);
  }

  /// Encodes a camera frame as a JPEG, 640 px wide.
  static Future<Uint8List> frameJpeg(img.Image frame) => compute(_frameJpeg, frame);
}

Uint8List _frameJpeg(img.Image frame) {
  final scaled = frame.width == 640 ? frame : img.copyResize(frame, width: 640);
  return img.encodeJpg(scaled, quality: 85);
}
