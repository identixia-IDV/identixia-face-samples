import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import 'analysis.dart';
import 'components.dart';
import 'engine.dart';
import 'support.dart';

// Liveness

class LivenessScreen extends StatefulWidget {
  const LivenessScreen({super.key});
  @override
  State<LivenessScreen> createState() => _LivenessScreenState();
}

class _LivenessScreenState extends State<LivenessScreen> {
  static const intro = 'Passive liveness detects printed photos, screens, and masks from a single image. Deepfake detection checks for generated or swapped faces.';
  Photo? photo;
  List<Mark> overlays = const [];
  List<Photo> frames = const [];
  List<Block> output = const [];
  bool busy = false;

  void _run() {
    final p = photo;
    if (p == null) return;
    perform((b) => setState(() => busy = b), (o) => setState(() => output = o), () async {
      final engine = Engine.instance;
      await requireBestShot(p, 'This selfie');
      final limit = Store.liveness;
      final blocks = <Block>[];
      final raw = <String, dynamic>{};
      var faces = <JSON>[];
      bool live(JSON f) {
        final d = dict(f['decision']);
        return d.isEmpty ? (scoreOf(f['score']) ?? 0) >= limit : text(d['verdict']) == 'pass';
      }

      if (engine.has('detectPresentationAttack')) {
        final r = await engine.call('detectPresentationAttack', {
          'input': imageInput(p),
          'options': {...Store.faceOptions, 'policy': 'liveness.passive.v1'},
        });
        raw['presentationAttack'] = r;
        final result = dict(r['result']);
        final s = scoreOf(result['score']) ?? 0;
        faces = list(result['faces']).map(dict).toList();
        final pass = live(result);
        blocks.addAll([
          VerdictBlock(pass ? Verdict.pass : Verdict.fail, pass ? 'Live person' : 'Presentation attack suspected',
              'Largest face ${text(result['faceId']) ?? 'f1'} · threshold ${fix(limit)}', pct(s)),
          Bar(s),
        ]);
      }
      if (engine.has('detectDeepfake')) {
        final r = await engine.call('detectDeepfake', {'input': imageInput(p), 'options': {'policy': 'deepfake.v1'}});
        raw['deepfake'] = r;
        final result = dict(r['result']);
        final s = scoreOf(result['score']) ?? 0;
        final d = dict(result['decision']);
        final pass = d.isEmpty ? s >= 0.5 : text(d['verdict']) == 'pass';
        blocks.add(VerdictBlock(pass ? Verdict.pass : Verdict.fail, pass ? 'No deepfake detected' : 'Deepfake suspected', 'Probability the face is authentic', pct(s)));
      }
      setState(() => overlays = [
            for (final f in faces)
              if (boxOf(f) != null)
                Mark(boxOf(f)!, '${text(f['faceId']) ?? ''} · ${live(f) ? 'Live' : 'Spoof'} ${pct(scoreOf(f['score']))}', live(f) ? Palette.pass : Palette.fail),
          ]);
      if (faces.length > 1) {
        blocks.add(TableBlock(['Face', 'Live score', 'Result'], [
          for (final f in faces) [text(f['faceId']) ?? '', pct(scoreOf(f['score'])), live(f) ? 'Live' : 'Spoof'],
        ]));
      }
      blocks.add(JsonBlock(raw));
      return blocks;
    });
  }

  void _runFrames() {
    final picked = frames;
    perform((b) => setState(() => busy = b), (o) => setState(() => output = o), () async {
      if (picked.isNotEmpty) await requireBestShot(picked.first, 'The first frame');
      final r = await Engine.instance.call('assessLiveness', {
        'input': {
          'media': {
            'frames': [for (var i = 0; i < picked.length; i++) {'frameSequence': i + 1, 'image': {'base64': picked[i].base64}}],
          },
        },
      });
      final result = dict(r['result']);
      final s = scoreOf(result['score']) ?? 0;
      final pass = text(dict(result['decision'])['verdict']) == 'pass';
      return [
        VerdictBlock(pass ? Verdict.pass : Verdict.fail, pass ? 'Live person' : 'Presentation attack suspected', 'Temporal liveness from five frames', pct(s)),
        JsonBlock(r),
      ];
    });
  }

  @override
  Widget build(BuildContext context) => spaced([
        Panel(children: [
          PhotoStage(photo, overlays: overlays, hint: 'Select a selfie. Every face is checked.', onPick: (p) => setState(() {
            photo = p.first;
            overlays = const [];
          })),
          pair(
            PhotoButton('Choose selfie', onPick: (p) => setState(() {
              photo = p.first;
              overlays = const [];
            })),
            PrimaryButton('Check liveness', busy: busy, enabled: photo != null, onPressed: _run),
          ),
          if (Engine.instance.has('assessLiveness')) ...[
            Padding(padding: const EdgeInsets.only(top: 6), child: Text('Video frames', style: style(16, weight: FontWeight.w600))),
            Text(frames.length == 5 ? 'Five frames selected.' : 'Choose a short video, paste frames, or pick five consecutive frames.',
                style: style(13, color: Palette.subtle)),
            PhotoStage(frames.isEmpty ? null : frames.first, hint: 'Five frames from a video or five photos.', onPick: (picked) {
              if (picked.length != 5) return;
              setState(() {
                frames = picked;
                photo = picked.first;
                overlays = const [];
              });
            }),
            pair(
              PhotoButton('Choose 5 frames', limit: 5, onPick: (picked) => setState(() {
                if (picked.length != 5) {
                  output = [ErrorBlock(SDKError('Select exactly five frames.'))];
                  return;
                }
                frames = picked;
                photo = picked.first;
                overlays = const [];
              })),
              SecondaryButton('Choose video', enabled: !busy, onPressed: () async {
                final file = await ImagePicker().pickVideo(source: ImageSource.gallery);
                if (file == null || !mounted) return;
                try {
                  final sampled = await videoFrames(file.path);
                  if (sampled.length != 5) throw SDKError('This video could not be read.');
                  setState(() {
                    frames = sampled;
                    photo = sampled.first;
                    overlays = const [];
                  });
                } catch (error) {
                  if (mounted) setState(() => output = [ErrorBlock(asSDKError(error))]);
                }
              }),
            ),
            SecondaryButton('Check five frames', enabled: frames.length == 5 && !busy, onPressed: _runFrames),
          ],
        ]),
        Panel(title: 'Result', children: [BlockList(output.isEmpty ? const [Note(intro)] : output)]),
      ], 14);
}

/// One camera frame, copied out of the stream so it can be converted on another isolate.
class CameraFrame {
  CameraFrame(CameraImage image, this.rotation, {this.unmirror = false})
      : width = image.width,
        height = image.height,
        bgra = image.format.group == ImageFormatGroup.bgra8888,
        planes = [for (final p in image.planes) Uint8List.fromList(p.bytes)],
        rowStrides = [for (final p in image.planes) p.bytesPerRow],
        pixelStrides = [for (final p in image.planes) p.bytesPerPixel ?? 1];
  final int width, height, rotation;
  final bool bgra, unmirror;
  final List<Uint8List> planes;
  final List<int> rowStrides, pixelStrides;
}

/// The frame upright, 640 px wide, as base64 JPEG.
String encodeCameraFrame(CameraFrame f) {
  img.Image picture;
  if (f.bgra) {
    picture = img.Image.fromBytes(width: f.width, height: f.height, bytes: f.planes[0].buffer, rowStride: f.rowStrides[0], numChannels: 4, order: img.ChannelOrder.bgra);
  } else {
    picture = img.Image(width: f.width, height: f.height);
    final y = f.planes[0], u = f.planes[1], v = f.planes[2];
    for (var row = 0; row < f.height; row++) {
      for (var col = 0; col < f.width; col++) {
        final luma = y[row * f.rowStrides[0] + col];
        final chroma = (row >> 1) * f.rowStrides[1] + (col >> 1) * f.pixelStrides[1];
        final cb = u[chroma] - 128, cr = v[math.min(chroma, v.length - 1)] - 128;
        picture.setPixelRgb(col, row, (luma + 1.402 * cr).round().clamp(0, 255), (luma - 0.344 * cb - 0.714 * cr).round().clamp(0, 255), (luma + 1.772 * cb).round().clamp(0, 255));
      }
    }
  }
  if (f.rotation != 0) picture = img.copyRotate(picture, angle: f.rotation);
  if (f.unmirror) picture = img.flipHorizontal(picture);
  picture = img.copyResize(picture, width: 640);
  return base64Encode(img.encodeJpg(picture, quality: 85));
}

/// Front-camera preview is already mirrored by the camera plugin. iOS also mirrors the analysis stream.
bool unmirrorAnalysisFrame(CameraDescription camera) =>
    Platform.isIOS && camera.lensDirection == CameraLensDirection.front;
