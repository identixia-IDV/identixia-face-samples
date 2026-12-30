import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import 'components.dart';
import 'engine.dart';
import 'liveness.dart';
import 'support.dart';

// Active liveness: the same oval, randomized challenges, and passive check as the native apps.

enum _Kind { turn, look, circle, blink, smile, mouth }

class _Challenge {
  _Challenge(this.kind, {this.left = true, this.up = true, this.clockwise = true});
  final _Kind kind;
  final bool left, up, clockwise;

  String get id => switch (kind) {
        _Kind.turn => left ? 'turn-left' : 'turn-right',
        _Kind.look => up ? 'look-up' : 'look-down',
        _Kind.circle => clockwise ? 'circle-clockwise' : 'circle-counterclockwise',
        _Kind.blink => 'blink',
        _Kind.smile => 'smile',
        _Kind.mouth => 'mouth',
      };

  String get title => switch (kind) {
        _Kind.turn => left ? 'Turn left' : 'Turn right',
        _Kind.look => up ? 'Look up' : 'Look down',
        _Kind.circle => 'Head circle',
        _Kind.blink => 'Blink',
        _Kind.smile => 'Smile',
        _Kind.mouth => 'Open mouth',
      };

  String get prompt => switch (kind) {
        _Kind.turn => left ? 'Slowly turn your head to the left' : 'Slowly turn your head to the right',
        _Kind.look => up ? 'Slowly look up' : 'Slowly look down',
        _Kind.circle => 'Slowly move your head in a circle',
        _Kind.blink => 'Blink your eyes',
        _Kind.smile => 'Smile',
        _Kind.mouth => 'Open your mouth',
      };

  IconData get icon => switch (kind) {
        _Kind.turn => left ? Icons.arrow_back_rounded : Icons.arrow_forward_rounded,
        _Kind.look => up ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
        _Kind.circle => Icons.rotate_right_rounded,
        _Kind.blink => Icons.visibility_rounded,
        _Kind.smile => Icons.sentiment_satisfied_alt_rounded,
        _Kind.mouth => Icons.record_voice_over_rounded,
      };

  bool get movement => kind == _Kind.turn || kind == _Kind.look || kind == _Kind.circle;
}

class _Guide {
  const _Guide(this.cx, this.cy, this.rx, this.ry);
  final double cx, cy, rx, ry;
}

class _Face {
  _Face(this.box, {this.yaw, this.pitch, this.eyes, this.smile, this.mouth});
  final Rect box;
  final double? yaw, pitch, eyes, smile, mouth;
}

class _Session {
  _Session(this.challenges, this.actions);
  final List<_Challenge> challenges;
  final int actions;
  String phase = 'positioning';
  int index = 0;
  bool armed = false;
  int held = 0;
  double progress = 0;
  DateTime phaseStarted = DateTime.now();
  DateTime? outsideSince;
  Offset? lastCenter;
  String? startFrame, middleFrame, endFrame;
  final List<Map<String, Object?>> results = [];
  final List<int> circle = [];
  double peak = 0;
  String? failure;
  _Guide guide = const _Guide(0.5, 0.42, 0.34, 0.30);

  static const turnDegrees = 22.0, lookDegrees = 14.0, circleDegrees = 12.0, frontal = 12.0;
  static const eyesClosed = 0.3, eyesOpen = 0.6, smile = 0.7, smileNeutral = 0.4, mouthOpen = 0.28, mouthClosed = 0.14;
  static const holdReadings = 2, positionTimeout = 20.0, actionTimeout = 8.0, outsideTolerance = 1.5;
  static const minFill = 0.55, maxFill = 1.05;

  String get prompt {
    if (failure != null) return failure!;
    return switch (phase) {
      'positioning' => 'Place your face inside the oval',
      'challenge' => armed ? challenges[index].prompt : 'Relax your face and look straight ahead',
      'final' => 'Look straight at the screen',
      'checking' => 'Verifying…',
      _ => '',
    };
  }

  double get sessionProgress {
    final steps = challenges.length + 1;
    return switch (phase) {
      'positioning' => 0,
      'challenge' => (index + progress) / steps,
      'final' => challenges.length / steps,
      _ => 1,
    };
  }

  List<String> get checkFrames => [startFrame, middleFrame, endFrame].whereType<String>().toList();

  String update(List<_Face> faces, Size frame) {
    if (failure != null || phase == 'checking' || phase == 'finished') return prompt;
    final elapsed = DateTime.now().difference(phaseStarted).inMilliseconds / 1000;
    final limit = phase == 'challenge' && challenges[index].kind == _Kind.circle ? actionTimeout * 1.6 : actionTimeout;
    if (phase == 'positioning' && elapsed > positionTimeout) return _fail('Could not find a steady face inside the oval in time.');
    if (phase != 'positioning' && elapsed > limit) return _fail('The challenge was not completed in time.');
    if (faces.length != 1) {
      held = 0;
      if (phase != 'positioning') {
        if (faces.length > 1) return _fail('A second face appeared during the challenge.');
        return _away('Keep your face inside the oval');
      }
      return faces.isEmpty ? 'Place your face inside the oval' : 'Only one person should be in view';
    }
    final face = faces.first;
    final center = Offset(face.box.center.dx / math.max(frame.width, 1), face.box.center.dy / math.max(frame.height, 1));
    final offset = math.sqrt(math.pow((center.dx - guide.cx) / guide.rx, 2) + math.pow((center.dy - guide.cy) / guide.ry, 2));
    final fill = face.box.width / math.max(frame.width, 1) / (2 * guide.rx);
    if (lastCenter != null && phase != 'positioning' && (center - lastCenter!).distance > 0.25) {
      return _fail('The face moved too fast or was replaced during the challenge.');
    }
    lastCenter = center;

    if (phase == 'positioning') {
      final yaw = face.yaw, pitch = face.pitch;
      if (yaw == null || pitch == null) {
        held = 0;
        return 'Hold still';
      }
      final say = fill < minFill
          ? 'Move closer'
          : fill > maxFill
              ? 'Move a little farther away'
              : offset > 0.3
                  ? 'Center your face in the oval'
                  : !_frontal(yaw, pitch)
                      ? 'Look straight at the screen'
                      : 'Hold still';
      if (say != 'Hold still') {
        held = 0;
        return say;
      }
      startFrame = _lastJpeg;
      held++;
      if (held >= holdReadings + 1) _begin(0);
      return say;
    }

    if (offset > 0.6 || fill < minFill * 0.7 || fill > maxFill * 1.25) return _away('Keep your face inside the oval');
    outsideSince = null;

    if (phase == 'challenge') return _challenge(face);
    if (phase == 'final') {
      final yaw = face.yaw, pitch = face.pitch;
      if (yaw != null && pitch != null && _frontal(yaw, pitch)) {
        endFrame = _lastJpeg;
        held++;
        if (held >= holdReadings) {
          phase = 'checking';
          phaseStarted = DateTime.now();
        }
        return 'Hold still';
      }
      held = 0;
      return 'Look straight at the screen';
    }
    return prompt;
  }

  String? _lastJpeg;

  void remember(String jpeg) => _lastJpeg = jpeg;

  String _challenge(_Face face) {
    final c = challenges[index];
    if (!armed) {
      if (_neutral(c, face)) {
        if (index == challenges.length ~/ 2 && middleFrame == null && c.movement) middleFrame = _lastJpeg;
        armed = true;
        held = 0;
        progress = 0;
        return c.prompt;
      }
      held = 0;
      return 'Relax your face and look straight ahead';
    }
    var done = false;
    switch (c.kind) {
      case _Kind.turn:
        final yaw = face.yaw, pitch = face.pitch;
        if (yaw != null && pitch != null) {
          final degrees = c.left ? yaw : -yaw;
          progress = _clamp(degrees / turnDegrees);
          peak = math.max(peak, degrees);
          done = _hold(degrees >= turnDegrees && pitch.abs() < turnDegrees);
        }
      case _Kind.look:
        final yaw = face.yaw, pitch = face.pitch;
        if (yaw != null && pitch != null) {
          final degrees = c.up ? pitch : -pitch;
          progress = _clamp(degrees / lookDegrees);
          peak = math.max(peak, degrees);
          done = _hold(degrees >= lookDegrees && yaw.abs() < turnDegrees);
        }
      case _Kind.circle:
        final yaw = face.yaw, pitch = face.pitch;
        if (yaw != null && pitch != null) done = _circle(c.clockwise, yaw, pitch);
      case _Kind.blink:
        final open = face.eyes;
        if (open != null) {
          if (open <= eyesClosed) {
            peak = math.max(peak, 1 - open);
            progress = 0.6;
          }
          done = progress >= 0.6 && open >= eyesOpen;
        }
      case _Kind.smile:
        final value = face.smile;
        if (value != null) {
          progress = _clamp(value / smile);
          peak = math.max(peak, value);
          done = _hold(value >= smile);
        }
      case _Kind.mouth:
        final value = face.mouth;
        if (value != null) {
          progress = _clamp(value / mouthOpen);
          peak = math.max(peak, value);
          done = _hold(value >= mouthOpen);
        }
    }
    if (done) {
      results.add({'challenge': c.id, 'peak': double.parse(peak.toStringAsFixed(2))});
      if (index + 1 < challenges.length) {
        _begin(index + 1);
      } else {
        phase = 'final';
        held = 0;
        phaseStarted = DateTime.now();
        return 'Look straight at the screen';
      }
    }
    return c.prompt;
  }

  bool _circle(bool clockwise, double yaw, double pitch) {
    const t = circleDegrees;
    final int sector;
    if (yaw >= t && pitch.abs() < t * 1.5) {
      sector = 0;
    } else if (pitch >= t * 0.8 && yaw.abs() < t * 1.8) {
      sector = 1;
    } else if (yaw <= -t && pitch.abs() < t * 1.5) {
      sector = 2;
    } else if (pitch <= -t * 0.8 && yaw.abs() < t * 1.8) {
      sector = 3;
    } else {
      return false;
    }
    final step = clockwise ? 1 : 3;
    if (circle.isEmpty) {
      circle.add(sector);
    } else if (sector == (circle.last + step) % 4) {
      circle.add(sector);
    } else if (sector != circle.last) {
      circle
        ..clear()
        ..add(sector);
    }
    progress = math.max(0, circle.length - 1) / 3;
    return circle.length >= 4;
  }

  bool _neutral(_Challenge c, _Face face) => switch (c.kind) {
        _Kind.turn || _Kind.look || _Kind.circle => face.yaw != null && face.pitch != null && _frontal(face.yaw!, face.pitch!),
        _Kind.blink => (face.eyes ?? 0) >= eyesOpen,
        _Kind.smile => (face.smile ?? 1) < smileNeutral,
        _Kind.mouth => (face.mouth ?? 1) < mouthClosed,
      };

  bool _frontal(double yaw, double pitch) => yaw.abs() < frontal && pitch.abs() < frontal * 1.6;
  bool _hold(bool ok) {
    held = ok ? held + 1 : 0;
    return held >= holdReadings;
  }

  double _clamp(double v) => v.clamp(0, 1);
  String _fail(String reason) {
    failure = reason;
    phase = 'finished';
    return reason;
  }

  String _away(String warning) {
    outsideSince ??= DateTime.now();
    held = 0;
    if (DateTime.now().difference(outsideSince!).inMilliseconds / 1000 > outsideTolerance) {
      return _fail('The face left the oval during the challenge.');
    }
    return warning;
  }

  void _begin(int next) {
    index = next;
    armed = false;
    held = 0;
    progress = 0;
    peak = 0;
    circle.clear();
    phase = 'challenge';
    phaseStarted = DateTime.now();
  }
}

List<_Challenge> _plan(Set<String> signals, int actions) {
  final kinds = <_Kind>[
    if (signals.contains('pose')) ...[_Kind.turn, _Kind.look, _Kind.circle],
    if (signals.contains('eyes')) _Kind.blink,
    if (signals.contains('smile')) _Kind.smile,
    if (signals.contains('mouth')) _Kind.mouth,
  ];
  if (kinds.isEmpty) kinds.add(_Kind.turn);
  final movement = kinds.where((k) => k == _Kind.turn || k == _Kind.look || k == _Kind.circle).toList();
  final expression = kinds.where((k) => k == _Kind.blink || k == _Kind.smile || k == _Kind.mouth).toList();
  final random = math.Random();
  final drawn = <_Kind>[];
  if (actions >= 2 && movement.isNotEmpty && expression.isNotEmpty) {
    drawn.add(movement[random.nextInt(movement.length)]);
    drawn.add(expression[random.nextInt(expression.length)]);
  }
  while (drawn.length < actions) {
    final options = kinds.where((k) => !drawn.contains(k)).toList();
    drawn.add((options.isEmpty ? kinds : options)[random.nextInt(options.isEmpty ? kinds.length : options.length)]);
  }
  drawn.shuffle(random);
  for (var i = 1; i < drawn.length; i++) {
    if (drawn[i] == drawn[i - 1]) {
      final j = drawn.indexWhere((k) => k != drawn[i]);
      if (j >= 0) {
        final swap = drawn[i];
        drawn[i] = drawn[j];
        drawn[j] = swap;
      }
    }
  }
  var left = random.nextBool();
  var up = random.nextBool();
  return [
    for (final kind in drawn)
      switch (kind) {
        _Kind.turn => () {
            final c = _Challenge(kind, left: left);
            left = !left;
            return c;
          }(),
        _Kind.look => () {
            final c = _Challenge(kind, up: up);
            up = !up;
            return c;
          }(),
        _Kind.circle => _Challenge(kind, clockwise: random.nextBool()),
        _ => _Challenge(kind),
      },
  ];
}

Set<String> _signals() {
  final engine = Engine.instance;
  final models = list(engine.config['modelFiles']).map((e) => '$e').join(' ');
  return {
    if (engine.has('estimateHeadPose')) 'pose',
    if (!engine.isRemote && engine.has('getFaceAttributes') && models.contains('eyes/eyes-m1')) 'eyes',
    if (!engine.isRemote && engine.has('getFaceAttributes') && models.contains('attributes/attributes-m3')) 'smile',
    if (!engine.isRemote && engine.has('getFaceLandmarks') && models.contains('landmarks/landmarks-m1')) 'mouth',
  };
}

class ActiveLivenessScreen extends StatefulWidget {
  const ActiveLivenessScreen({required this.visible, super.key});
  final bool visible;
  @override
  State<ActiveLivenessScreen> createState() => _ActiveLivenessScreenState();
}

class _ActiveLivenessScreenState extends State<ActiveLivenessScreen> {
  CameraController? camera;
  CameraImage? latest;
  bool running = false;
  bool cancelled = false;
  String prompt = '';
  String? error;
  _Session? session;
  List<Block> output = const [];
  Size view = Size.zero;
  Rect oval = Rect.zero;

  @override
  void didUpdateWidget(ActiveLivenessScreen old) {
    super.didUpdateWidget(old);
    if (!widget.visible && running) _cancel();
  }

  @override
  void dispose() {
    cancelled = true;
    camera?.dispose();
    super.dispose();
  }

  void _cancel() {
    cancelled = true;
  }

  Future<void> _startCamera() async {
    final cameras = await availableCameras();
    final front = cameras.where((c) => c.lensDirection == CameraLensDirection.front).firstOrNull;
    if (front == null) throw SDKError('This device has no front camera.');
    final controller = CameraController(front, ResolutionPreset.medium,
        enableAudio: false, imageFormatGroup: defaultTargetPlatform == TargetPlatform.iOS ? ImageFormatGroup.bgra8888 : ImageFormatGroup.yuv420);
    camera = controller;
    try {
      await controller.initialize();
    } on CameraException catch (error) {
      throw SDKError(error.code.contains('AccessDenied') || error.code.contains('ermission')
          ? 'Allow camera access in Settings to run the challenge.'
          : error.description ?? error.code);
    }
    latest = null;
    await controller.startImageStream((image) => latest = image);
    if (mounted) setState(() {});
  }

  Future<void> _stopCamera() async {
    final controller = camera;
    camera = null;
    latest = null;
    if (mounted) setState(() {});
    if (controller == null) return;
    try {
      if (controller.value.isStreamingImages) await controller.stopImageStream();
    } catch (_) {}
    await controller.dispose();
  }

  Future<({String jpeg, Size size})?> _frame() async {
    final image = latest, controller = camera;
    if (image == null || controller == null) return null;
    final jpeg = await compute(encodeCameraFrame, CameraFrame(image, controller.description.sensorOrientation, unmirror: unmirrorAnalysisFrame(controller.description)));
    final picture = img.decodeJpg(base64Decode(jpeg));
    if (picture == null) return null;
    return (jpeg: jpeg, size: Size(picture.width.toDouble(), picture.height.toDouble()));
  }

  void _mapGuide(Size frame) {
    final s = session;
    if (s == null || view == Size.zero || oval == Rect.zero || frame == Size.zero) return;
    final scale = math.max(view.width / frame.width, view.height / frame.height);
    final left = (view.width - frame.width * scale) / 2;
    final top = (view.height - frame.height * scale) / 2;
    s.guide = _Guide(
      1 - (oval.center.dx - left) / scale / frame.width,
      (oval.center.dy - top) / scale / frame.height,
      oval.width / 2 / scale / frame.width,
      oval.height / 2 / scale / frame.height,
    );
  }

  Future<List<_Face>> _read(String jpeg, _Session s) async {
    final needs = <String>{'pose'};
    if (s.phase == 'challenge') {
      final kind = s.challenges[s.index].kind;
      if (kind == _Kind.blink) needs.add('eyes');
      if (kind == _Kind.smile) needs.add('smile');
      if (kind == _Kind.mouth) needs.add('mouth');
    }
    final image = {
      'media': {'image': {'base64': jpeg}}
    };
    final responses = <JSON>[];
    Future<void> call(String op, List<String> fields) async {
      try {
        responses.add(await Engine.instance.call(op, {'input': image, 'options': {'maxFaces': 2}, 'fields': fields}));
      } on SDKError catch (error) {
        if (error.code != 'no_face') rethrow;
        responses.add({});
      }
    }

    if (needs.contains('pose')) await call('estimateHeadPose', ['faces.boundingBox', 'faces.headPose']);
    if (needs.contains('eyes') || needs.contains('smile')) {
      await call('getFaceAttributes', [
        'faces.boundingBox',
        if (needs.contains('eyes')) 'faces.attributes.eyesOpen',
        if (needs.contains('smile')) 'faces.attributes.smile',
      ]);
    }
    if (needs.contains('mouth')) await call('getFaceLandmarks', ['faces.boundingBox', 'faces.landmarks']);
    final faces = list(dict(responses.isEmpty ? null : responses.first['result'])['faces']).map(dict).toList();
    return [
      for (final face in faces)
        if (boxOf(face) != null)
          _Face(
            boxOf(face)!,
            yaw: number(dict(face['headPose'])['yaw']) ?? _first(responses, face, (f) => number(dict(f['headPose'])['yaw'])),
            pitch: number(dict(face['headPose'])['pitch']) ?? _first(responses, face, (f) => number(dict(f['headPose'])['pitch'])),
            eyes: _eyes(face) ?? _first(responses, face, _eyes),
            smile: number(dict(dict(face['attributes'])['smile'])['score']) ?? _first(responses, face, (f) => number(dict(dict(f['attributes'])['smile'])['score'])),
            mouth: _mouth(face) ?? _first(responses, face, _mouth),
          ),
    ];
  }

  double? _first(List<JSON> responses, JSON face, double? Function(JSON) read) {
    final box = boxOf(face);
    if (box == null) return null;
    for (final response in responses.skip(1)) {
      for (final other in list(dict(response['result'])['faces']).map(dict)) {
        final b = boxOf(other);
        if (b != null && b.overlaps(box)) {
          final value = read(other);
          if (value != null) return value;
        }
      }
    }
    return null;
  }

  double? _eyes(JSON face) {
    final eyes = dict(dict(face['attributes'])['eyesOpen']);
    final values = [number(dict(eyes['left'])['openness']), number(dict(eyes['right'])['openness'])].whereType<double>().toList();
    if (values.isEmpty) return null;
    return values.reduce((a, b) => a + b) / values.length;
  }

  double? _mouth(JSON face) {
    final points = list(dict(face['landmarks'])['points']).map(dict).toList();
    if (points.length < 27) return null;
    Offset p(int i) => Offset(number(points[i]['x']) ?? 0, number(points[i]['y']) ?? 0);
    final width = (p(23) - p(22)).distance;
    if (width < 1) return null;
    return (p(26) - p(25)).distance / width;
  }

  Future<void> _start() async {
    final signals = _signals();
    final actions = Store.actions;
    final challenges = _plan(signals, actions);
    final current = _Session(challenges, actions);
    setState(() {
      output = const [];
      error = null;
      running = true;
      cancelled = false;
      session = current;
      prompt = 'Place your face inside the oval';
    });
    try {
      await _startCamera();
      while (!cancelled && current.failure == null && current.phase != 'checking') {
        final shot = await _frame();
        if (cancelled) throw _Cancelled();
        if (shot == null) {
          await Future.delayed(const Duration(milliseconds: 80));
          continue;
        }
        current.remember(shot.jpeg);
        _mapGuide(shot.size);
        final faces = await _read(shot.jpeg, current);
        if (cancelled) throw _Cancelled();
        final say = current.update(faces, shot.size);
        if (mounted) setState(() => prompt = say);
        await Future.delayed(const Duration(milliseconds: 40));
      }
      if (cancelled) throw _Cancelled();
      if (current.failure != null) throw SDKError(current.failure!);
      if (mounted) setState(() => prompt = 'Verifying…');
      final scores = <double>[];
      final frames = current.checkFrames;
      for (final frame in frames.length <= 3 ? frames : frames.sublist(frames.length - 3)) {
        final r = await Engine.instance.call('detectPresentationAttack', {
          'input': {
            'media': {
              'image': {'base64': frame}
            }
          },
          'options': {'policy': 'liveness.passive.v1', 'faceSelection': 'largest'},
        });
        scores.add(scoreOf(dict(r['result'])['score']) ?? 0);
      }
      double? same;
      if (Engine.instance.has('compareFaces') && frames.length > 1) {
        final r = await Engine.instance.call('compareFaces', {
          'input': {
            'probe': {
              'subject': {
                'image': {'base64': frames.first}
              }
            },
            'reference': {
              'subject': {
                'image': {'base64': frames.last}
              }
            },
          },
          'options': {'faceSelection': 'largest'},
        });
        same = scoreOf(dict(r['result'])['similarityScore']);
      }
      final limit = Store.liveness;
      final changed = same != null && same < Store.threshold;
      final live = !changed && scores.isNotEmpty && scores.every((s) => s >= limit);
      final lowest = scores.isEmpty ? null : scores.reduce(math.min);
      if (mounted) {
        setState(() {
          prompt = live ? 'Live person' : 'Liveness check failed';
          output = [
            VerdictBlock(live ? Verdict.pass : Verdict.fail, live ? 'Live person' : 'Liveness check failed',
                live ? 'Every challenge and the passive check passed.' : (changed ? 'The face at the end is not the face at the start.' : 'The passive check did not pass.'),
                pct(lowest)),
            if (lowest != null) Bar(lowest),
            JsonBlock({
              'challenges': [for (final c in challenges) c.id],
              'results': current.results,
              'passiveScores': scores,
              if (same != null) 'sameFace': same,
            }),
          ];
        });
      }
    } catch (error) {
      final message = error is _Cancelled ? 'Challenge cancelled.' : asSDKError(error).display;
      if (mounted) {
        setState(() {
          prompt = message;
          output = [VerdictBlock(Verdict.warn, 'Challenge not completed', message)];
        });
      }
    } finally {
      await _stopCamera();
      if (mounted) setState(() => running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = camera;
    final ready = controller != null && controller.value.isInitialized;
    final current = session;
    if (!running && output.isEmpty) {
      final signals = _signals();
      final expressions = [
        if (signals.contains('eyes')) 'blink',
        if (signals.contains('smile')) 'smile',
        if (signals.contains('mouth')) 'open your mouth',
      ];
      final moves = 'turn, tilt, or circle your head${expressions.isEmpty ? '' : ', ${expressions.join(', ')}'}';
      return spaced([
        Panel(children: [
          Row(children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(color: Palette.signal, shape: BoxShape.circle),
              child: const Icon(Icons.sentiment_satisfied_alt_rounded, color: Colors.white, size: 30),
            ),
            const Gap(14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Liveness check', style: style(22, weight: FontWeight.w700)),
                Text('Proves a real person is in front of the camera.', style: style(13, color: Palette.subtle)),
              ]),
            ),
          ]),
          _intro('1', 'Fit your face in the oval', 'Good light, face uncovered, no one else in view.'),
          _intro('2', 'Follow ${Store.actions} random instructions', 'You may be asked to $moves. Each one is different.'),
          _intro('3', 'Get your result', 'Takes about fifteen seconds.'),
          if (error != null) VerdictView(Verdict.warn, 'Camera unavailable', error, null),
          PrimaryButton('Start liveness check', onPressed: _start),
          Text('Frames are processed on this device and are not stored.', style: style(12, color: Palette.subtle)),
        ]),
      ], 14);
    }
    return spaced([
      Panel(children: [
        if (ready)
          ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: AspectRatio(
              aspectRatio: 3 / 4,
              child: LayoutBuilder(builder: (context, box) {
                view = Size(box.maxWidth, box.maxHeight);
                final height = math.min(box.maxHeight * 0.72, box.maxWidth * 0.82 / 0.75);
                final width = height * 0.75;
                oval = Rect.fromCenter(center: Offset(box.maxWidth / 2, box.maxHeight * 0.08 + height / 2), width: width, height: height);
                return Stack(fit: StackFit.expand, children: [
                  FittedBox(
                    fit: BoxFit.cover,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                      width: controller.value.previewSize?.height ?? 480,
                      height: controller.value.previewSize?.width ?? 640,
                      child: CameraPreview(controller),
                    ),
                  ),
                  CustomPaint(painter: _OvalPainter(oval, current?.sessionProgress ?? 0)),
                  if (current != null && current.phase == 'challenge' && current.armed)
                    Align(
                      alignment: Alignment.topCenter,
                      child: Padding(
                        padding: EdgeInsets.only(top: oval.bottom + 16),
                        child: Icon(current.challenges[current.index].icon, color: Colors.white, size: 36),
                      ),
                    ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 18),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(color: const Color(0xcc06143a), borderRadius: BorderRadius.circular(99)),
                        child: Text(prompt, textAlign: TextAlign.center, style: style(15, weight: FontWeight.w700, color: Colors.white)),
                      ),
                    ),
                  ),
                ]);
              }),
            ),
          )
        else
          SizedBox(height: 220, child: Center(child: Text(prompt.isEmpty ? 'Starting the camera…' : prompt, style: style(14, color: Palette.subtle)))),
        if (running) SecondaryButton('Cancel', onPressed: _cancel),
        if (!running) PrimaryButton('Start liveness check', onPressed: _start),
      ]),
      if (current != null)
        Panel(title: 'Challenges', children: [
          for (var i = 0; i < current.challenges.length; i++)
            Row(children: [
              Icon(current.challenges[i].icon, size: 18, color: i < current.index || current.phase == 'checking' || current.phase == 'finished' ? Palette.pass : Palette.subtle),
              const Gap(8),
              Text(current.challenges[i].title, style: style(14, weight: current.phase == 'challenge' && current.index == i ? FontWeight.w700 : FontWeight.w400)),
            ]),
        ]),
      if (output.isNotEmpty) Panel(title: 'Result', children: [BlockList(output)]),
    ], 14);
  }

  Widget _intro(String n, String title, String detail) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: Palette.signal.withValues(alpha: 0.1), shape: BoxShape.circle),
          child: Text(n, style: style(13, weight: FontWeight.w700, color: Palette.signal)),
        ),
        const Gap(12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: style(15, weight: FontWeight.w600)),
            Text(detail, style: style(13, color: Palette.subtle)),
          ]),
        ),
      ]);
}

class _Cancelled implements Exception {}

class _OvalPainter extends CustomPainter {
  _OvalPainter(this.oval, this.progress);
  final Rect oval;
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final mask = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(oval);
    canvas.drawPath(mask, Paint()..color = const Color(0x9e06143a));
    canvas.drawOval(oval, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..color = const Color(0x59ffffff));
    if (progress > 0) {
      canvas.drawArc(oval, -math.pi / 2, math.pi * 2 * progress.clamp(0, 1), false, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xff38bdf8));
    }
  }

  @override
  bool shouldRepaint(_OvalPainter old) => old.oval != oval || old.progress != progress;
}
