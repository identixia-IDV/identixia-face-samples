import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import 'components.dart';
import 'engine.dart';
import 'liveness.dart';
import 'support.dart';

// Tracker

class _Track {
  _Track(this.id);
  final String id;
  String? personId;
  int visits = 1;
  int frames = 0;
  bool ended = false;
  DateTime started = DateTime.now();
  DateTime last = DateTime.now();
  double best = -1;
  String? thumb;
  JSON latest = {};
}

class TrackerScreen extends StatefulWidget {
  const TrackerScreen({required this.visible, super.key});
  final bool visible;
  @override
  State<TrackerScreen> createState() => _TrackerScreenState();
}

class _TrackerScreenState extends State<TrackerScreen> {
  CameraController? camera;
  CameraImage? latest;
  bool running = false;
  bool stopping = false;
  bool startedOnce = false;
  String? sessionId;
  String? error;
  final tracks = <String, _Track>{};
  final known = <String, String>{};
  final assigned = <String, String>{};
  final personTracks = <String, Set<String>>{};
  final confirming = <String>{};
  var personSeq = 0;
  var faces = <(Rect, String, Color)>[];
  Size frameSize = Size.zero;
  int frames = 0;
  double fps = 0;
  late List<String> attributes = Store.trackerAttributes;

  static List<String> get available {
    final engine = Engine.instance;
    const names = ['headPose', 'occludedZones', 'age', 'gender', 'ethnicity', 'smile', 'eyesOpen', 'glasses', 'headwear', 'facialHair', 'hairType', 'hairColor'];
    return names.where((name) {
      if (name == 'headPose') return engine.has('estimateHeadPose');
      if (name == 'occludedZones') return engine.has('assessFaceQuality');
      return engine.has('getFaceAttributes') || engine.has('analyzeFaces');
    }).toList();
  }

  @override
  void didUpdateWidget(TrackerScreen old) {
    super.didUpdateWidget(old);
    if (!widget.visible && running) _stop();
  }

  @override
  void dispose() {
    stopping = true;
    camera?.dispose();
    super.dispose();
  }

  String _field(String name) => name == 'headPose'
      ? 'faces.headPose'
      : name == 'occludedZones'
          ? 'faces.quality.occludedZones'
          : 'faces.attributes.$name';

  Future<void> _start() async {
    setState(() {
      running = true;
      stopping = false;
      startedOnce = true;
      error = null;
      tracks.clear();
      known.clear();
      assigned.clear();
      personTracks.clear();
      confirming.clear();
      personSeq = 0;
      frames = 0;
      fps = 0;
    });
    try {
      final cameras = await availableCameras();
      final front = cameras.where((c) => c.lensDirection == CameraLensDirection.front).firstOrNull ?? cameras.firstOrNull;
      if (front == null) throw SDKError('This device has no camera.');
      final controller = CameraController(front, ResolutionPreset.low,
          enableAudio: false, imageFormatGroup: Platform.isIOS ? ImageFormatGroup.bgra8888 : ImageFormatGroup.yuv420);
      camera = controller;
      await controller.initialize();
      await controller.startImageStream((image) => latest = image);
      final started = await Engine.instance.call('startSession', {
        'input': {
          'kind': 'capture',
          'eventFields': ['faces.boundingBox', 'faces.quality.bestShot', ...attributes.map(_field)],
          'trackMaxMissedFrames': Store.trackMaxMissedFrames,
          'reidentify': Store.reidentify,
          'reidentifyThreshold': Store.reidentifyThreshold,
        },
      });
      sessionId = text(dict(started['result'])['sessionId']);
      var after = 0;
      final clock = Stopwatch()..start();
      var last = DateTime.now();
      while (!stopping && mounted) {
        final image = latest;
        if (image == null) {
          await Future.delayed(const Duration(milliseconds: 60));
          continue;
        }
        latest = null;
        final frame = await compute(encodeCameraFrame, CameraFrame(image, controller.description.sensorOrientation, unmirror: unmirrorAnalysisFrame(controller.description)));
        if (stopping) break;
        frames += 1;
        final r = await Engine.instance.call('submitFrame', {
          'input': {
            'sessionId': sessionId,
            'frame': {'frameSequence': frames, 'timestampMs': clock.elapsedMilliseconds, 'image': {'base64': frame}},
          },
        });
        final seen = <String>{};
        final drawn = <(Rect, String, Color)>[];
        for (final face in list(dict(r['result'])['faces']).map(dict)) {
          final trackId = text(face['trackId']) ?? '';
          final box = boxOf(face);
          final shot = scoreOf(dict(face['quality'])['bestShot']);
          final ready = shot != null && shot >= Store.bestShot;
          if (!ready && !tracks.containsKey(trackId)) {
            if (box != null) drawn.add((box, shot == null ? 'Retake' : '${pct(shot)} · Retake', Palette.retake));
            continue;
          }
          final confirmed = await _identify(trackId, box, shot, frame);
          final personId = confirmed ?? (Store.reidentify ? null : text(face['personId']));
          final track = tracks.putIfAbsent(trackId, () => _Track(trackId));
          track
            ..personId = personId ?? track.personId
            ..visits = personId == null ? 1 : (personTracks[personId]?.length ?? 1)
            ..frames += 1
            ..ended = false
            ..last = DateTime.now()
            ..latest = face;
          if (ready && shot > track.best && box != null) {
            track.best = shot;
            track.thumb = await compute(_cropFace, (frame, box.left, box.top, box.width, box.height));
          }
          seen.add(trackId);
          if (box != null) {
            final who = _label(track.personId, trackId);
            final label = who + (track.visits > 1 ? ' · back' : '') + (shot == null ? '' : ' · ${pct(shot)} · ${ready ? 'Ready' : 'Retake'}');
            final index = int.tryParse((track.personId ?? trackId).replaceAll(RegExp(r'\D'), '')) ?? 1;
            drawn.add((box, label, shot == null ? faceColor(index - 1) : (ready ? Palette.pass : Palette.retake)));
          }
        }
        faces = drawn;
        final sideways = controller.description.sensorOrientation % 180 != 0;
        final rotatedW = sideways ? image.height.toDouble() : image.width.toDouble();
        final rotatedH = sideways ? image.width.toDouble() : image.height.toDouble();
        frameSize = Size(640, rotatedH * 640 / rotatedW);
        for (final track in tracks.values) {
          if (!seen.contains(track.id)) track.ended = true;
        }
        final now = DateTime.now();
        final rate = 1000 / math.max(1, now.difference(last).inMilliseconds);
        fps = fps == 0 ? rate : fps * 0.85 + rate * 0.15;
        last = now;
        if (mounted) setState(() {});
        final read = await Engine.instance.call('readSessionEvents', {
          'input': {'sessionId': sessionId, 'afterEventSequence': after},
        });
        final result = dict(read['result']);
        after = number(result['nextEventSequence'])?.toInt() ?? after;
      }
    } catch (caught) {
      if (mounted) setState(() => error = asSDKError(caught).display);
    } finally {
      await _close();
    }
  }

  Future<void> _stop() async {
    stopping = true;
  }

  Future<void> _close() async {
    final id = sessionId;
    sessionId = null;
    if (id != null) {
      try {
        await Engine.instance.call('finishSession', {'input': {'sessionId': id}});
      } catch (_) {}
    }
    final controller = camera;
    camera = null;
    latest = null;
    faces = [];
    frameSize = Size.zero;
    for (final track in tracks.values) {
      track.ended = true;
    }
    if (controller != null) {
      try {
        if (controller.value.isStreamingImages) await controller.stopImageStream();
      } catch (_) {}
      await controller.dispose();
    }
    if (mounted) setState(() => running = false);
  }

  Future<String?> _identify(String track, Rect? box, double? shot, String frame) async {
    if (assigned[track] != null) return assigned[track];
    if (!Store.reidentify || !Engine.instance.has('compareFaces') || box == null || shot == null || shot < Store.bestShot || confirming.contains(track)) return assigned[track];
    confirming.add(track);
    try {
      final crop = await compute(_cropFace, (frame, box.left, box.top, box.width, box.height));
      if (crop == null) return null;
      String? bestId;
      var bestScore = -1.0;
      for (final entry in known.entries) {
        final r = await Engine.instance.call('compareFaces', {
          'input': {
            'probe': {'subject': {'image': {'base64': crop}}},
            'reference': {'subject': {'image': {'base64': entry.value}}},
          },
          'options': {'faceSelection': 'largest'},
        });
        final score = scoreOf(dict(r['result'])['similarityScore']) ?? 0;
        if (score > bestScore) {
          bestScore = score;
          bestId = entry.key;
        }
      }
      final personId = bestId != null && bestScore >= Store.reidentifyThreshold ? bestId : 'person-${++personSeq}';
      known.putIfAbsent(personId, () => crop);
      assigned[track] = personId;
      personTracks.putIfAbsent(personId, () => <String>{}).add(track);
      return personId;
    } catch (_) {
      return null;
    } finally {
      confirming.remove(track);
    }
  }

  static String _label(String? personId, String trackId) {
    final n = int.tryParse((personId ?? '').replaceAll(RegExp(r'\D'), ''));
    return n == null ? trackId : 'Person $n';
  }

  List<(String, String)> _measurements(JSON face) {
    return attributes.map((name) {
      if (name == 'headPose') {
        final pose = dict(face['headPose']);
        if (pose.isEmpty) return null;
        return ('Head pose', ['yaw', 'pitch', 'roll'].map((k) => '$k ${number(pose[k])?.round() ?? '–'}°').join(' · '));
      }
      if (name == 'occludedZones') {
        final zones = dict(face['quality'])['occludedZones'];
        if (zones == null) return null;
        final n = list(zones).length;
        return ('Occluded', n == 0 ? 'None' : '$n zone${n == 1 ? '' : 's'}');
      }
      final value = dict(face['attributes'])[name];
      return value == null ? null : (readable(name), valueText(value));
    }).whereType<(String, String)>().toList();
  }

  @override
  Widget build(BuildContext context) {
    final controller = camera;
    final ready = controller != null && controller.value.isInitialized;
    final sorted = tracks.values.toList()
      ..sort((a, b) {
        final ended = (a.ended ? 1 : 0).compareTo(b.ended ? 1 : 0);
        return ended != 0 ? ended : b.last.compareTo(a.last);
      });
    final people = tracks.values.map((t) => t.personId).whereType<String>().toSet();
    return spaced([
      Panel(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: AspectRatio(
            aspectRatio: 3 / 4,
            child: ColoredBox(
              color: hex(0x06143a),
              child: running && ready
                  ? Stack(fit: StackFit.expand, children: [
                      FittedBox(
                        fit: BoxFit.cover,
                        clipBehavior: Clip.hardEdge,
                        child: SizedBox(
                          width: frameSize.width > 0 ? frameSize.width : controller.value.previewSize?.height ?? 480,
                          height: frameSize.height > 0 ? frameSize.height : controller.value.previewSize?.width ?? 640,
                          child: CameraPreview(controller),
                        ),
                      ),
                      CustomPaint(painter: _TrackPainter(faces, frameSize, mirror: camera?.description.lensDirection == CameraLensDirection.front)),
                      Positioned(
                        left: 10,
                        top: 10,
                        child: Wrap(spacing: 6, children: [
                          _Chip('${fps.round()} fps'),
                          _Chip('${faces.length} ${faces.length == 1 ? 'face' : 'faces'}'),
                          _Chip('${tracks.length} ${tracks.length == 1 ? 'track' : 'tracks'}'),
                          if (people.isNotEmpty) _Chip(people.length == 1 ? '1 person' : '${people.length} people'),
                        ]),
                      ),
                    ])
                  : Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Container(
                          width: 60,
                          height: 60,
                          decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [Color(0xff0a52d6), Color(0xff00b8f0)])),
                          child: const Icon(Icons.center_focus_strong_rounded, color: Colors.white, size: 30),
                        ),
                        const Gap(10),
                        Text('Live face tracking', style: style(18, weight: FontWeight.w700, color: Colors.white)),
                        const Gap(8),
                        Text('Every face gets a track that follows it from frame to frame, with its best shot and the measurements you choose. A person who leaves and comes back is recognized as the same person.',
                            textAlign: TextAlign.center, style: style(13, color: Colors.white70)),
                      ]),
                    ),
            ),
          ),
        ),
        if (error != null) Text(error!, style: style(14, color: Palette.fail)),
        running ? SecondaryButton('Stop', onPressed: _stop) : PrimaryButton(startedOnce ? 'Track again' : 'Start tracking', onPressed: _start),
      ]),
      Panel(title: 'Measurements', children: [
        Text('Each track always gets its box and best-shot score. Add the measurements to run on every frame; each adds its own network.',
            style: style(13, color: Palette.subtle)),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final name in available)
            ChoiceChip(
              label: Text(readable(name)),
              selected: attributes.contains(name),
              onSelected: running
                  ? null
                  : (on) {
                      setState(() {
                        attributes = on ? [...attributes, name] : attributes.where((n) => n != name).toList();
                        Store.trackerAttributes = attributes;
                      });
                    },
            ),
        ]),
        if (running) Text('Stop tracking to change the measurements.', style: style(12, color: Palette.subtle)),
      ]),
      Panel(title: 'Tracks', children: [
        if (sorted.isEmpty) Text('Tracks appear here with their best shot as faces enter the camera.', style: style(14, color: Palette.subtle)),
        for (final track in sorted.take(24))
          Container(
            padding: const EdgeInsets.all(10),
            decoration: card(Palette.ink, Palette.edge, 16),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 76,
                  height: 76,
                  child: track.thumb == null
                      ? const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xff0036f0), Color(0xff00e5ff)])))
                      : Image.memory(base64Decode(track.thumb!), fit: BoxFit.cover),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: 6, runSpacing: 4, children: [
                    Text(_label(track.personId, track.id), style: style(15, weight: FontWeight.w700)),
                    if (track.visits > 1) _Badge('Returned · visit ${track.visits}', Palette.signal),
                    _Badge(track.ended ? 'Ended' : 'In view', track.ended ? Palette.subtle : Palette.pass),
                  ]),
                  Text('${track.personId == null ? '' : '${track.id} · '}${track.frames} frame${track.frames == 1 ? '' : 's'} · ${track.last.difference(track.started).inMilliseconds / 1000} s · best shot ${pct(track.best < 0 ? null : track.best)}',
                      style: style(12, color: Palette.subtle)),
                  for (final item in _measurements(track.latest))
                    Row(children: [
                      SizedBox(width: 96, child: Text(item.$1, style: style(12, color: Palette.subtle))),
                      Expanded(child: Text(item.$2, style: style(12, weight: FontWeight.w600))),
                    ]),
                ]),
              ),
            ]),
          ),
      ]),
    ], 14);
  }
}

String? _cropFace((String, double, double, double, double) job) {
  final image = img.decodeImage(base64Decode(job.$1));
  if (image == null) return null;
  final side = math.max(job.$4, job.$5) * 1.5;
  final left = (job.$2 + job.$4 / 2 - side / 2).clamp(0, image.width - 1).toInt();
  final top = (job.$3 + job.$5 / 2 - side / 2).clamp(0, image.height - 1).toInt();
  final width = math.min(side, image.width - left).toInt();
  final height = math.min(side, image.height - top).toInt();
  if (width < 8 || height < 8) return null;
  final crop = img.copyCrop(image, x: left, y: top, width: width, height: height);
  return base64Encode(Uint8List.fromList(img.encodeJpg(crop, quality: 85)));
}

class _Chip extends StatelessWidget {
  const _Chip(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(99)),
        child: Text(label, style: style(12, weight: FontWeight.w600, color: Colors.white)),
      );
}

class _TrackPainter extends CustomPainter {
  _TrackPainter(this.faces, this.frame, {required this.mirror});
  final List<(Rect, String, Color)> faces;
  final Size frame;
  final bool mirror;

  @override
  void paint(Canvas canvas, Size size) {
    if (frame.width <= 0 || frame.height <= 0) return;
    final scale = math.max(size.width / frame.width, size.height / frame.height);
    final dx = (size.width - frame.width * scale) / 2, dy = (size.height - frame.height * scale) / 2;
    for (final face in faces) {
      final box = face.$1;
      final left = dx + box.left * scale, right = dx + box.right * scale;
      final rect = Rect.fromLTRB(mirror ? size.width - right : left, dy + box.top * scale, mirror ? size.width - left : right, dy + box.bottom * scale);
      final paint = Paint()
        ..color = face.$3
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5;
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(8)), paint);
      final text = TextPainter(text: TextSpan(text: face.$2, style: style(12, weight: FontWeight.w700, color: Colors.white)), textDirection: TextDirection.ltr)..layout();
      final tag = Rect.fromLTWH(rect.left, math.max(0, rect.top - text.height - 10), text.width + 12, text.height + 6);
      canvas.drawRRect(RRect.fromRectAndRadius(tag, const Radius.circular(6)), Paint()..color = face.$3);
      text.paint(canvas, Offset(tag.left + 6, tag.top + 3));
    }
  }

  @override
  bool shouldRepaint(covariant _TrackPainter old) => old.faces != faces || old.frame != frame || old.mirror != mirror;
}

class _Badge extends StatelessWidget {
  const _Badge(this.label, this.color);
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(99)),
        child: Text(label, style: style(11, weight: FontWeight.w600, color: color)),
      );
}
