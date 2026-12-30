import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import 'engine.dart';

Color hex(int value) => Color(0xff000000 | value);

class Palette {
  static final ink = hex(0xf4f8fe);
  static final paper = hex(0x102f51);
  static final subtle = hex(0x4d6681);
  static final edge = hex(0xd6e3f1);
  static final signal = hex(0x064ac4);
  static final pass = hex(0x0e9f6e);
  static final fail = hex(0xd63f5f);
  static final retake = hex(0xe0662b);
}

final faceColors = [0x0a52d6, 0xe0662b, 0x0e9f6e, 0xb83fd6, 0xd6a20a, 0x0aa7c4, 0xd63f5f, 0x5b6b7f].map(hex).toList();
Color faceColor(int index) => faceColors[index % faceColors.length];

// JSON values are Map<String, dynamic>, List, String, num, bool, or null.

typedef JSON = Map<String, dynamic>;

JSON dict(Object? value) => value is Map ? value.cast<String, dynamic>() : <String, dynamic>{};
List<dynamic> list(Object? value) => value is List ? value : const [];
String? text(Object? value) => value is String ? value : null;
double? number(Object? value) => value is num && value.isFinite ? value.toDouble() : null;
bool failed(JSON response) => response['error'] != null || (number(dict(response['metadata'])['status']) ?? 0) < 0;

/// A score is either a number or an object with a numeric `value`.
double? scoreOf(Object? value) => number(value) ?? number(dict(value)['value']);

String pct(double? v) => v == null ? '–' : '${(v * 100).toStringAsFixed(1)}%';
String fix(double? v, [int digits = 2]) => v == null ? '–' : v.toStringAsFixed(digits);

String readable(String key) {
  final out = StringBuffer();
  for (var i = 0; i < key.length; i++) {
    final ch = key[i];
    final upper = ch != ch.toLowerCase();
    bool lower(int j) => j >= 0 && j < key.length && key[j] != key[j].toUpperCase();
    if (upper && i > 0 && (lower(i - 1) || lower(i + 1))) out.write(' ');
    out.write(ch);
  }
  final s = out.toString();
  return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

String valueText(Object? value) {
  if (value == null) return '–';
  if (value is bool) return value ? 'Yes' : 'No';
  if (value is num) {
    final n = value.toDouble();
    return n == n.roundToDouble() && n.abs() < 1e9 ? n.toInt().toString() : n.toStringAsFixed(2);
  }
  if (value is Map) {
    final o = dict(value);
    if (o.containsKey('value')) {
      final score = number(o['score']) ?? number(o['openness']);
      return valueText(o['value']) + (score == null ? '' : ' · ${pct(score)}');
    }
    final keys = o.keys.toList()..sort();
    return keys.map((k) => '${readable(k)} ${valueText(o[k])}').join(', ');
  }
  if (value is List) return value.map(valueText).join(', ');
  return value.toString().replaceAll('_', ' ');
}

String prettyJSON(Object? value) => const JsonEncoder.withIndent('  ').convert(value);

/// Clipboard image bytes, or null when the clipboard has no photo.
Future<Uint8List?> pasteImage() async {
  try {
    final data = await Engine.runtime.invokeMethod<Uint8List>('pasteImage');
    return data;
  } catch (_) {
    return null;
  }
}

/// Five JPEG frames sampled from a video file.
Future<List<Photo>> videoFrames(String path) async {
  final raw = await Engine.runtime.invokeMethod<List<dynamic>>('videoFrames', {'path': path}) ?? const [];
  final photos = <Photo>[];
  for (final item in raw) {
    final bytes = item is Uint8List ? item : Uint8List.fromList(List<int>.from(item as List));
    final photo = await Photo.load(bytes);
    if (photo != null) photos.add(photo);
  }
  return photos;
}

/// Refuses a photo whose largest face is below the best-shot threshold.
Future<void> requireBestShot(Photo photo, [String label = 'This photo']) async {
  if (!Engine.instance.has('assessFaceQuality')) return;
  final r = await Engine.instance.call('assessFaceQuality', {
    'input': {
      'media': {
        'image': {'base64': photo.base64}
      }
    },
    'options': {'faceSelection': 'largest'},
    'fields': ['faces.quality.bestShot'],
  });
  final faces = list(dict(r['result'])['faces']).map(dict);
  final score = faces.isEmpty ? null : scoreOf(dict(faces.first['quality'])['bestShot']);
  if (score == null) throw SDKError('$label needs a clear face.');
  if (score < Store.bestShot) {
    throw SDKError('$label: best shot ${pct(score)} is below the ${pct(Store.bestShot)} threshold.');
  }
}

Rect? boxOf(JSON face) {
  final b = dict(face['boundingBox']);
  final x = number(b['x']), y = number(b['y']), w = number(b['width']), h = number(b['height']);
  if (x == null || y == null || w == null || h == null) return null;
  return Rect.fromLTWH(x, y, w, h);
}

JSON merged(JSON a, JSON b) => {...a, ...b};

String plural(int count, String word) => '$count $word${count == 1 ? '' : 's'}';

// Photos

/// A picked photo, upright and at most 1600 px on its long side, with the JPEG sent to the SDK.
class Photo {
  Photo(this.jpeg, this.width, this.height);
  final Uint8List jpeg;
  final int width;
  final int height;
  late final String base64 = base64Encode(jpeg);

  static Future<Photo?> load(Uint8List bytes, {int maxSide = 1600, int quality = 92}) async {
    final out = await compute(_prepare, (bytes, maxSide, quality));
    return out == null ? null : Photo(out.$1, out.$2, out.$3);
  }

  Future<String> thumbnail() async => (await load(jpeg, maxSide: 160, quality: 80))?.base64 ?? '';
}

(Uint8List, int, int)? _prepare((Uint8List, int, int) job) {
  final decoded = img.decodeImage(job.$1);
  if (decoded == null) return null;
  var upright = img.bakeOrientation(decoded);
  final scale = math.min(1.0, job.$2 / math.max(upright.width, upright.height));
  if (scale < 1) {
    upright = img.copyResize(upright, width: (upright.width * scale).round(), height: (upright.height * scale).round(), interpolation: img.Interpolation.average);
  }
  return (img.encodeJpg(upright, quality: job.$3), upright.width, upright.height);
}

// Settings

/// Workspace settings, stored under the same keys as the web workspace.
class Store {
  static late SharedPreferences prefs;
  static Future<void> init() async => prefs = await SharedPreferences.getInstance();

  static String string(String key, String fallback) => prefs.getString('ix.$key') ?? fallback;
  static void setString(String key, String value) => prefs.setString('ix.$key', value);
  static List<String> strings(String key, List<String> fallback) {
    final raw = prefs.getString('ix.$key');
    return raw == null ? fallback : list(jsonDecode(raw)).whereType<String>().toList();
  }

  static void setStrings(String key, List<String> value) => prefs.setString('ix.$key', jsonEncode(value));
  static Map<String, String> _map(String key) {
    final raw = prefs.getString('ix.$key');
    return raw == null ? {} : dict(jsonDecode(raw)).map((k, v) => MapEntry(k, '$v'));
  }

  static final defaults = <String, Object>{};

  /// Reads config.yaml defaults so Settings starts from the product file.
  static void applyConfig(String yaml) {
    String section = '';
    for (final raw in yaml.split('\n')) {
      final line = raw.split(' #').first.trimRight();
      if (line.trim().isEmpty || line.trimLeft().startsWith('#')) continue;
      if (!line.startsWith(' ')) {
        section = line.split(':').first.trim();
        continue;
      }
      final cut = line.indexOf(':');
      if (cut < 0) continue;
      final key = line.substring(0, cut).trim();
      var value = line.substring(cut + 1).trim().replaceAll('"', '').replaceAll("'", '');
      Object parsed = value;
      if (value.startsWith('[') && value.endsWith(']')) {
        parsed = value.substring(1, value.length - 1).split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
      } else if (value == 'true' || value == 'false') {
        parsed = value == 'true';
      } else if (double.tryParse(value) != null) {
        parsed = double.parse(value);
      }
      defaults['$section.$key'] = parsed;
    }
  }

  static double _num(String key, String path, double fallback) =>
      double.tryParse(string(key, '')) ?? (defaults[path] is num ? (defaults[path] as num).toDouble() : fallback);
  static int _int(String key, String path, int fallback) =>
      int.tryParse(string(key, '')) ?? (defaults[path] is num ? (defaults[path] as num).toInt() : fallback);

  static double get threshold => _num('threshold', 'recognition.threshold', 0.7);
  static set threshold(double v) => setString('threshold', '$v');
  static double get liveness => _num('liveness', 'liveness.threshold', 0.5);
  static set liveness(double v) => setString('liveness', '$v');
  static double get bestShot => _num('bestShot', 'identity.autoCaptureQuality', 0.6);
  static set bestShot(double v) => setString('bestShot', '$v');
  static int get maxFaces => _int('maxFaces', 'detection.maxFaces', 10);
  static set maxFaces(int v) => setString('maxFaces', '$v');
  static int get actions => _int('actions', 'liveness.actions', 3);
  static set actions(int v) => setString('actions', '$v');
  static int get minimumAge => int.tryParse(string('minimumAge', '')) ?? 18;
  static set minimumAge(int v) => setString('minimumAge', '$v');
  static String get faceSelection => string('faceSelection', defaults['detection.faceSelection'] as String? ?? 'all');
  static set faceSelection(String v) => setString('faceSelection', v);
  static int get trackMaxMissedFrames => _int('trackMaxMissedFrames', 'tracker.maxMissedFrames', 10);
  static set trackMaxMissedFrames(int v) => setString('trackMaxMissedFrames', '$v');
  /// Recognize a person who leaves and comes back: their new track gets the same person id.
  static bool get reidentify => string('reidentify', '${defaults['tracker.reidentify'] ?? true}') == 'true';
  static set reidentify(bool v) => setString('reidentify', '$v');
  static double get reidentifyThreshold => _num('reidentifyThreshold', 'tracker.reidentifyThreshold', 0.7);
  static set reidentifyThreshold(double v) => setString('reidentifyThreshold', '$v');
  static List<String> get trackerAttributes {
    final configured = (defaults['tracker.attributes'] as List?)?.whereType<String>().where((n) => n != 'bestShot').toList() ?? const ['headPose'];
    return strings('trackerAttributes', configured.isEmpty ? const ['headPose'] : configured);
  }
  static set trackerAttributes(List<String> v) => setStrings('trackerAttributes', v);
  static String get galleryId => string('galleryId', 'workspace');
  static set galleryId(String v) => setString('galleryId', v);
  static String get server => string('server', 'http://127.0.0.1:9470/execute');
  static set server(String v) => setString('server', v);
  static String get token => string('token', '');
  static set token(String v) => setString('token', v);
  static Map<String, String> get names => _map('names');
  static set names(Map<String, String> v) => setString('names', jsonEncode(v));
  static Map<String, String> get thumbs => _map('thumbs');
  static set thumbs(Map<String, String> v) => setString('thumbs', jsonEncode(v));

  static JSON get faceOptions => {'maxFaces': maxFaces, 'faceSelection': faceSelection};
}

/// The attribute and quality fields the Attributes and Quality tabs request.
class Fields {
  static const attributes = {
    'server': ['age', 'gender', 'ethnicity', 'emotion', 'smile', 'glasses', 'facialHair', 'hairColor', 'hairType', 'headwear', 'mask', 'makeup', 'occlusion'],
    'mobile': ['age', 'gender', 'ethnicity', 'smile', 'eyesOpen', 'headwear', 'glasses', 'facialHair', 'hairType', 'hairColor'],
  };
  static const quality = {
    'server': {1: ['bestShot', 'blurriness', 'exposure', 'eyesClosed', 'occludedZones', 'angles'], 2: ['blur', 'brightness', 'noise']},
    'mobile': {1: ['headPose', 'bestShot', 'occludedZones']},
  };

  static String get family => Engine.instance.isRemote ? 'server' : 'mobile';
  static int get qualityMethod => family == 'server' && Store.string('qualityMethod', '1') == '2' ? 2 : 1;
  static set qualityMethod(int v) => Store.setString('qualityMethod', '$v');
  static List<String> get allAttributes => attributes[family] ?? const [];
  static List<String> get allQuality => quality[family]?[qualityMethod] ?? const [];
  static String get attributeKey => 'attributes.$family';
  static String get qualityKey => 'quality.$family.$qualityMethod';
  static List<String> get pickedAttributes {
    final on = Store.strings(attributeKey, allAttributes);
    return allAttributes.where(on.contains).toList();
  }

  static List<String> get pickedQuality {
    final on = Store.strings(qualityKey, allQuality);
    return allQuality.where(on.contains).toList();
  }

  static List<String> get attributeFields => pickedAttributes.map((a) => 'faces.attributes.$a').toList();
  static List<String> get qualityFields {
    final on = pickedQuality;
    if (family == 'mobile') return on.map((m) => m == 'headPose' ? 'faces.headPose' : 'faces.quality.$m').toList();
    return on.length == allQuality.length ? ['faces.quality'] : on.map((m) => 'faces.quality.$m').toList();
  }

  static String get attributeMethod => Store.string('attributeMethod', '');
  static set attributeMethod(String v) => Store.setString('attributeMethod', v);
  static JSON get attributeOptions => family == 'server' && attributeMethod.isNotEmpty ? {'attributeMethod': int.tryParse(attributeMethod) ?? 1} : {};
  static JSON get qualityOptions => family == 'server' ? {'qualityMethod': qualityMethod} : {};
}
